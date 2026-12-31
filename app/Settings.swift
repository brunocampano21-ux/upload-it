import AppKit
import ServiceManagement
import SwiftUI

/// Ajustes guardados de la app.
enum Prefs {
    static let d = UserDefaults.standard

    static func registerDefaults() {
        d.register(defaults: ["layout": "esquina", "corner": "ad", "camOn": true, "camID": "", "audio": "master",
                              "countdown": true, "shortcut": "cmdShift6", "autoUpdate": true])
    }

    static var layout: String { get { d.string(forKey: "layout") ?? "esquina" } set { d.set(newValue, forKey: "layout") } }
    static var corner: String { d.string(forKey: "corner") ?? "ad" }
    static var camOn: Bool { get { d.bool(forKey: "camOn") } set { d.set(newValue, forKey: "camOn") } }
    static var camID: String { get { d.string(forKey: "camID") ?? "" } set { d.set(newValue, forKey: "camID") } }
    static var audio: String { d.string(forKey: "audio") ?? "master" }
    static var countdown: Bool { d.bool(forKey: "countdown") }
    static var shortcut: String { d.string(forKey: "shortcut") ?? "cmdShift6" }
    static var autoUpdate: Bool { d.bool(forKey: "autoUpdate") }
    static var onboarded: Bool { get { d.bool(forKey: "onboarded") } set { d.set(newValue, forKey: "onboarded") } }

    /// Última zona grabada (0..1, origen arriba a la izquierda) y su pantalla.
    static var lastZone: (crop: CGRect, display: CGDirectDisplayID)? {
        get {
            guard let z = d.dictionary(forKey: "lastZone"), let x = z["x"] as? Double, let y = z["y"] as? Double,
                  let w = z["w"] as? Double, let h = z["h"] as? Double, let id = z["display"] as? Int else { return nil }
            return (CGRect(x: x, y: y, width: w, height: h), CGDirectDisplayID(id))
        }
        set {
            guard let v = newValue else { d.removeObject(forKey: "lastZone"); return }
            d.set(["x": Double(v.crop.minX), "y": Double(v.crop.minY), "w": Double(v.crop.width), "h": Double(v.crop.height),
                   "display": Int(v.display)], forKey: "lastZone")
        }
    }

    /// Proporción ancho/alto de la zona según el formato del clip (vídeo de 1080x1920).
    static func aspect(for layout: String) -> Double { layout == "arriba" ? 1080.0 / 1152.0 : 1080.0 / 1920.0 }

    static let layouts: [(String, String)] = [("esquina", "Cámara encima"), ("arriba", "Cámara arriba"), ("pantalla", "Solo pantalla")]
    static let corners: [(String, String)] = [("ad", "Arriba a la derecha"), ("ai", "Arriba a la izquierda"),
                                              ("bd", "Abajo a la derecha"), ("bi", "Abajo a la izquierda")]
    static let shortcuts: [(String, String)] = [("cmdShift6", "⇧⌘6"), ("ctrlOptCmdU", "⌃⌥⌘U"), ("none", "Sin atajo")]

    static var shortcutLabel: String { shortcuts.first { $0.0 == shortcut }?.1 ?? "" }
    static var layoutName: String { layouts.first { $0.0 == layout }?.1 ?? "" }
}

struct SettingsView: View {
    @AppStorage("layout") private var layout = "esquina"
    @AppStorage("corner") private var corner = "ad"
    @AppStorage("camOn") private var camOn = true
    @AppStorage("camID") private var camID = ""
    @AppStorage("audio") private var audio = "master"
    @AppStorage("countdown") private var countdown = true
    @AppStorage("shortcut") private var shortcut = "cmdShift6"
    @AppStorage("autoUpdate") private var autoUpdate = true
    @ObservedObject private var updater = Updater.shared
    @State private var cameras: [[String: Any]] = Recorder.cameras()
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Clip vertical") {
                Picker("Formato", selection: $layout) {
                    ForEach(Prefs.layouts, id: \.0) { Text($0.1).tag($0.0) }
                }
                if layout == "esquina" {
                    Picker("Esquina de la cámara", selection: $corner) {
                        ForEach(Prefs.corners, id: \.0) { Text($0.1).tag($0.0) }
                    }
                }
                if layout != "pantalla" {
                    Toggle("Cámara", isOn: $camOn)
                    if camOn {
                        Picker("Qué cámara", selection: $camID) {
                            Text("La predeterminada").tag("")
                            ForEach(cameras.indices, id: \.self) { i in
                                Text(cameras[i]["name"] as? String ?? "Cámara").tag(cameras[i]["id"] as? String ?? "")
                            }
                        }
                    }
                }
                Picker("Sonido", selection: $audio) {
                    Text("Máster de Ableton").tag("master")
                    Text("Sin sonido").tag("none")
                }
                Toggle("Cuenta atrás de 3 segundos", isOn: $countdown)
            }
            Section("General") {
                Picker("Atajo para grabar", selection: $shortcut) {
                    ForEach(Prefs.shortcuts, id: \.0) { Text($0.1).tag($0.0) }
                }
                .onChange(of: shortcut) { _ in NotificationCenter.default.post(name: .uploaditShortcutChanged, object: nil) }
                Toggle("Abrir Upload-it al encender el Mac", isOn: $atLogin)
                    .onChange(of: atLogin) { on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { atLogin = SMAppService.mainApp.status == .enabled }
                    }
            }
            Section("Cuentas") {
                HStack {
                    Text("YouTube, Instagram y el texto de las publicaciones se configuran en el panel.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Abrir panel") { AppDelegate.shared?.showPanel(path: "") }
                }
            }
            Section("Actualizaciones") {
                HStack {
                    Text("Versión \(Updater.currentVersion)")
                    Spacer()
                    if updater.busy { ProgressView().controlSize(.small) }
                    Button("Buscar ahora") { Task { await updater.check(silent: false) } }.disabled(updater.busy)
                }
                Toggle("Buscar actualizaciones automáticamente", isOn: $autoUpdate)
                if !updater.status.isEmpty { Text(updater.status).foregroundStyle(.secondary) }
                if let u = updater.available {
                    Button("Instalar la versión \(u.version)") { Task { await updater.install() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(updater.busy)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { cameras = Recorder.cameras(); atLogin = SMAppService.mainApp.status == .enabled }
    }
}

extension Notification.Name {
    static let uploaditShortcutChanged = Notification.Name("uploaditShortcutChanged")
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Ajustes de Upload-it"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
