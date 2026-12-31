import AppKit
import WebKit

/// Puente entre el panel (JavaScript) y las funciones nativas.
/// Desde la página: await window.webkit.messageHandlers.uploadit.postMessage({ cmd, args })
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    private weak var window: MainWindowController?
    private let picker = ZonePicker()
    private let overlay = FrameOverlay()
    private let recorder = Recorder()
    private let shots = Snapshotter()

    init(window: MainWindowController) {
        self.window = window
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else {
            replyHandler(nil, "Mensaje no válido")
            return
        }
        let args = body["args"] as? [String: Any] ?? [:]
        Task { @MainActor in
            do {
                let result = try await self.handle(cmd, args)
                replyHandler(result, nil)
            } catch let e as AppError {
                replyHandler(nil, e.message)
            } catch {
                replyHandler(nil, Recorder.explain(error))
            }
        }
    }

    private func handle(_ cmd: String, _ args: [String: Any]) async throws -> Any {
        switch cmd {
        case "info":
            return ["cameras": Recorder.cameras(),
                    "screenAccess": CGPreflightScreenCaptureAccess(),
                    "display": Int(CGMainDisplayID()),
                    "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""]

        case "pick":
            window?.window?.orderOut(nil)
            let result = await picker.pick(aspect: number(args["aspect"]) ?? 0)
            window?.bringBack()
            return result

        case "snapshot":
            return try await shots.capture(displayID: display(args["display"]))

        case "arm":
            let id = display(args["display"])
            guard let screen = NSScreen.with(id: id) else { throw AppError("No encuentro la pantalla.") }
            let zone = cocoaRect(crop(args["crop"]), on: screen)
            focusAbleton()
            await overlay.show(around: zone, countdown: Int(number(args["countdown"]) ?? 0))
            return true

        case "record":
            let id = display(args["display"])
            let scale = NSScreen.with(id: id)?.backingScaleFactor ?? 2
            try await recorder.start(displayID: id, crop: crop(args["crop"]), scale: scale,
                                     camera: (args["cam"] as? Bool) ?? false, cameraID: args["camId"] as? String)
            return true

        case "stop":
            let result = await recorder.stop()
            overlay.hide()
            window?.bringBack()
            return result

        case "cancel":
            _ = await recorder.stop()
            overlay.hide()
            window?.bringBack()
            return true

        case "openScreenSettings":
            CGRequestScreenCaptureAccess()
            if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(u)
            }
            return true

        case "openExternal":
            if let s = args["url"] as? String, let u = URL(string: s) { NSWorkspace.shared.open(u) }
            return true

        default:
            throw AppError("Orden desconocida: \(cmd)")
        }
    }

    // MARK: utilidades

    private func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

    private func display(_ v: Any?) -> CGDirectDisplayID {
        let n = (v as? NSNumber)?.uint32Value ?? 0
        if n != 0, NSScreen.screens.contains(where: { $0.displayID == n }) { return n }
        return CGMainDisplayID()
    }

    /// Zona en coordenadas 0..1 con el origen arriba a la izquierda.
    private func crop(_ v: Any?) -> CGRect {
        let d = v as? [String: Any] ?? [:]
        let x = min(max(number(d["x"]) ?? 0, 0), 1), y = min(max(number(d["y"]) ?? 0, 0), 1)
        let w = min(max(number(d["w"]) ?? 1, 0.02), 1 - x), h = min(max(number(d["h"]) ?? 1, 0.02), 1 - y)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// La misma zona en coordenadas de pantalla de AppKit (origen abajo a la izquierda).
    private func cocoaRect(_ c: CGRect, on screen: NSScreen) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.minX + c.minX * f.width, y: f.maxY - (c.minY + c.height) * f.height,
                      width: c.width * f.width, height: c.height * f.height)
    }
}
