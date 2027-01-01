import AppKit
import WebKit

/// Puente entre el panel (JavaScript) y la app.
/// Desde la página: await window.webkit.messageHandlers.uploadit.postMessage({ cmd, args })
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else {
            replyHandler(nil, "Mensaje no válido")
            return
        }
        let args = body["args"] as? [String: Any] ?? [:]
        switch cmd {
        case "info", "getSettings":
            replyHandler(["version": Updater.currentVersion, "layout": Prefs.layout, "layoutName": Prefs.layoutName,
                          "camOn": Prefs.camOn, "meme": !Prefs.meme.isEmpty, "audio": Prefs.audio, "countdown": Prefs.countdown,
                          "shortcut": Prefs.shortcutLabel, "corner": Prefs.corner,
                          "format": Prefs.formatLabel, "size": "\(Prefs.outSize.w) × \(Prefs.outSize.h)"], nil)
        case "capture":
            AppDelegate.shared?.capture.showTool()
            replyHandler(true, nil)
        case "openSettings":
            AppDelegate.shared?.showSettings()
            replyHandler(true, nil)
        case "zoom":
            AppDelegate.shared?.zoomPanel(args["on"] as? Bool ?? false)
            replyHandler(true, nil)
        case "dragTake":
            AppDelegate.shared?.dragTake(path: args["path"] as? String ?? "", n: args["n"] as? Int ?? 1)
            replyHandler(true, nil)
        case "openExternal":
            if let s = args["url"] as? String, let u = URL(string: s) { NSWorkspace.shared.open(u) }
            replyHandler(true, nil)
        default:
            replyHandler(nil, "Orden desconocida: \(cmd)")
        }
    }
}
