import AppKit
import ServiceManagement
import SwiftUI

/// Ajustes guardados de la app.
enum Prefs {
    static let d = UserDefaults.standard

    static func registerDefaults() {
        d.register(defaults: ["layout": "esquina", "corner": "ad", "camOn": true, "camID": "", "audio": "master", "mic": false,
                              "countdown": true, "shortcut": "cmdShift6", "autoUpdate": true,
                              "format": "9x16", "preview": true, "res": 1080, "fps": 30, "mbps": 0, "customW": 1080, "customH": 1920])
    }

    static var layout: String { get { d.string(forKey: "layout") ?? "esquina" } set { d.set(newValue, forKey: "layout") } }
    static var corner: String { d.string(forKey: "corner") ?? "ad" }
    static var camOn: Bool { get { d.bool(forKey: "camOn") } set { d.set(newValue, forKey: "camOn") } }
    static var camID: String { get { d.string(forKey: "camID") ?? "" } set { d.set(newValue, forKey: "camID") } }
    /// Foto, GIF o vídeo que sale en el hueco de la cámara (vacío: la cámara de verdad).
    static var meme: String {
        get { let p = d.string(forKey: "meme") ?? ""; return FileManager.default.fileExists(atPath: p) ? p : "" }
        set { d.set(newValue, forKey: "meme") }
    }
    static var audio: String { d.string(forKey: "audio") ?? "master" }
    static var mic: Bool { d.bool(forKey: "mic") }
    static var micID: String { d.string(forKey: "micID") ?? "" }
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

    // MARK: tamaño del vídeo

    struct Format { let id: String; let label: String; let name: String; let w: Int; let h: Int; let info: String }
    /// La pantalla que usa «Pantalla entera».
    static var fullDisplay: CGDirectDisplayID {
        get { let v = d.integer(forKey: "fullDisplay"); return v > 0 ? CGDirectDisplayID(v) : CGMainDisplayID() }
        set { d.set(Int(newValue), forKey: "fullDisplay") }
    }
    /// 1920 de ancho con la misma forma que la pantalla, para que no se recorte nada.
    private static var screenSize: (w: Int, h: Int) {
        let b = CGDisplayBounds(fullDisplay)
        guard b.width > 0, b.height > 0 else { return (1920, 1200) }
        let h = Int((1920 * b.height / b.width / 2).rounded()) * 2
        return (1920, min(3840, max(240, h)))
    }
    static var formats: [Format] { [
        Format(id: "9x16", label: "9:16", name: "Vertical 9:16", w: 1080, h: 1920,
               info: "TikTok, Reels de Instagram, YouTube Shorts e historias. Ocupa toda la pantalla del móvil."),
        Format(id: "4x5", label: "4:5", name: "Vertical 4:5", w: 1080, h: 1350,
               info: "Publicación normal de Instagram o Facebook. En el feed se ve más grande que un vídeo cuadrado."),
        Format(id: "1x1", label: "1:1", name: "Cuadrado", w: 1080, h: 1080,
               info: "Feed de Instagram, X o LinkedIn. Se ve igual en móvil y ordenador."),
        Format(id: "16x9", label: "16:9", name: "Horizontal 16:9", w: 1920, h: 1080,
               info: "Vídeo normal de YouTube, X o una web. En el móvil se ve con bandas."),
        Format(id: "screen", label: "Pantalla", name: "Pantalla entera", w: screenSize.w, h: screenSize.h,
               info: "Toda tu pantalla sin recortar nada. En YouTube puede verse con una franja fina a los lados."),
    ] }
    static var format: String { get { d.string(forKey: "format") ?? "9x16" } set { d.set(newValue, forKey: "format") } }
    static var liveMix: Bool { d.object(forKey: "liveMix") == nil ? true : d.bool(forKey: "liveMix") }
    static var preview: Bool { get { d.bool(forKey: "preview") } set { d.set(newValue, forKey: "preview") } }
    static var customW: Int { get { even(d.integer(forKey: "customW"), 1080) } set { d.set(newValue, forKey: "customW") } }
    static var customH: Int { get { even(d.integer(forKey: "customH"), 1920) } set { d.set(newValue, forKey: "customH") } }
    private static func even(_ v: Int, _ fallback: Int) -> Int { v < 240 || v > 3840 ? fallback : v / 2 * 2 }

    // MARK: calidad del clip

    static let resolutions: [(Int, String)] = [(720, "720p"), (1080, "1080p"), (1440, "1440p")]
    static let frameRates: [(Int, String)] = [(30, "30 fps"), (60, "60 fps")]
    static let bitrates: [(Int, String)] = [(0, "Automático"), (8, "8 Mbps · unos 60 MB por minuto"),
                                            (12, "12 Mbps · unos 90 MB por minuto"), (20, "20 Mbps · unos 150 MB por minuto")]
    static var res: Int { let v = d.integer(forKey: "res"); return resolutions.contains { $0.0 == v } ? v : 1080 }
    static var fps: Int { d.integer(forKey: "fps") == 60 ? 60 : 30 }
    static var mbps: Int { let v = d.integer(forKey: "mbps"); return bitrates.contains { $0.0 == v } ? v : 0 }

    /// Tamaño de un formato a la resolución elegida (las medidas de la lista son las de 1080p).
    static func scaled(_ w: Int, _ h: Int) -> (w: Int, h: Int) {
        let k = min(Double(res) / 1080, 3840 / Double(max(w, h)))
        return (Int((Double(w) * k / 2).rounded()) * 2, Int((Double(h) * k / 2).rounded()) * 2)
    }
    /// Tamaño del vídeo final en píxeles. El personalizado se respeta tal cual.
    static var outSize: (w: Int, h: Int) {
        if let f = formats.first(where: { $0.id == format }) { return scaled(f.w, f.h) }
        return (customW, customH)
    }
    /// Texto corto para la mini barra ("9:16" o "1200×1600").
    static var formatLabel: String { formats.first { $0.id == format }?.label ?? "\(customW)×\(customH)" }

    /// Proporción ancho/alto de la zona: con «Cámara arriba» la pantalla ocupa el 60 % de abajo.
    static func aspect(for layout: String) -> Double {
        let (w, h) = outSize
        let screenH = layout == "arriba" && camOn ? h - max(2, Int((Double(h) * 0.4 / 2).rounded()) * 2) : h
        return Double(w) / Double(screenH)
    }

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
    @AppStorage("mic") private var mic = false
    @AppStorage("micID") private var micID = ""
    @AppStorage("countdown") private var countdown = true
    @AppStorage("shortcut") private var shortcut = "cmdShift6"
    @AppStorage("autoUpdate") private var autoUpdate = true
    @AppStorage("format") private var format = "9x16"
    @AppStorage("customW") private var customW = 1080
    @AppStorage("customH") private var customH = 1920
    @AppStorage("res") private var res = 1080
    @AppStorage("fps") private var fps = 30
    @AppStorage("mbps") private var mbps = 0
    @AppStorage("liveMix") private var liveMix = true
    @ObservedObject private var updater = Updater.shared
    @State private var cameras: [[String: Any]] = Recorder.cameras()
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("Clip vertical") {
                Picker("Diseño", selection: $layout) {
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
                Picker("Micrófono (hablar en el vídeo)", selection: Binding(
                    get: { mic ? micID : "none" },
                    set: { mic = $0 != "none"; if $0 != "none" { micID = $0 } })) {
                    Text("Sin micrófono").tag("none")
                    Text("El predeterminado del Mac").tag("")
                    ForEach(MicCapture.devices(), id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                Toggle("Cuenta atrás de 3 segundos", isOn: $countdown)
                Picker("Tamaño del vídeo", selection: $format) {
                    ForEach(Prefs.formats, id: \.id) { f in
                        let s = Prefs.scaled(f.w, f.h)
                        Text("\(f.name) · \(s.w)×\(s.h)").tag(f.id)
                    }
                    Text("Personalizado").tag("custom")
                }
                if format == "custom" {
                    HStack {
                        TextField("Ancho", value: $customW, format: .number.grouping(.never)).frame(width: 80)
                        Text("×")
                        TextField("Alto", value: $customH, format: .number.grouping(.never)).frame(width: 80)
                        Text("píxeles").foregroundStyle(.secondary)
                    }
                }
                Text((Prefs.formats.first { $0.id == format })?.info ?? "El tamaño que tú quieras, entre 240 y 3840 píxeles por lado.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Calidad del clip") {
                Toggle("Montar mientras grabo (el clip sale al momento)", isOn: $liveMix)
                Picker("Resolución", selection: $res) {
                    ForEach(Prefs.resolutions, id: \.0) { Text($0.1).tag($0.0) }
                }
                Picker("Fotogramas", selection: $fps) {
                    ForEach(Prefs.frameRates, id: \.0) { Text($0.1).tag($0.0) }
                }
                Picker("Bitrate", selection: $mbps) {
                    ForEach(Prefs.bitrates, id: \.0) { Text($0.1).tag($0.0) }
                }
                Text("Para redes, 1080p es lo recomendable: 1440p y 60 fps pesan más, cargan más el Mac y cada red puede reducirlos. El tamaño personalizado no cambia con la resolución.")
                    .font(.callout).foregroundStyle(.secondary)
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
        .frame(width: 520, height: 680)
        .onAppear { cameras = Recorder.cameras(); atLogin = SMAppService.mainApp.status == .enabled }
    }
}

extension Notification.Name {
    static let uploaditShortcutChanged = Notification.Name("uploaditShortcutChanged")
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    var isOpen: Bool { window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 680),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Ajustes de Upload-it"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            window = w
        }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        activateApp()
    }
}
