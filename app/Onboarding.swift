import AppKit
import AVFoundation
import SwiftUI

/// Guía corta del primer arranque. Se puede saltar o pasar pasos.
struct OnboardingView: View {
    var onFinish: () -> Void
    var onStep: (Int) -> Void = { _ in }
    @State private var step = 0
    @State private var screenOK = CGPreflightScreenCaptureAccess()
    @State private var cameraOK = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    @State private var ableton = false
    private let ticker = Timer.publish(every: 1.2, on: .main, in: .common).autoconnect()
    private let total = 4

    private static let spectrum = LinearGradient(colors: [Color(red: 0.86, green: 0.1, blue: 0), Color(red: 1, green: 0.55, blue: 0),
                                                          Color(red: 0.93, green: 0.93, blue: 0), Color(red: 0, green: 0.82, blue: 0.25),
                                                          Color(red: 0.05, green: 0.25, blue: 1)],
                                                 startPoint: .leading, endPoint: .trailing)

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Self.spectrum).frame(height: 3).opacity(0.9)
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<total, id: \.self) { i in
                        Capsule().fill(i == step ? Color.white : Color.white.opacity(0.22))
                            .frame(width: i == step ? 18 : 6, height: 6)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: step)
                Spacer()
                if step < total - 1 {
                    Button("Saltar") { onFinish() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 28).padding(.top, 22)

            Spacer(minLength: 12)
            Group {
                switch step {
                case 0: welcome
                case 1: permissions
                case 2: connect
                default: howTo
                }
            }
            .frame(maxWidth: 420)
            .transition(.opacity)
            Spacer(minLength: 12)

            HStack {
                if step > 0 { Button("Atrás") { step -= 1 }.controlSize(.large) }
                Spacer()
                Button(step == total - 1 ? "Empezar" : "Siguiente") {
                    if step == total - 1 { onFinish() } else { step += 1 }
                }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(28)
        }
        .frame(width: 560, height: 500)
        .background(Color(white: 0.07))
        .preferredColorScheme(.dark)
        .onReceive(ticker) { _ in refresh() }
        .onChange(of: step) { _, now in onStep(now) }
        .onAppear { refresh() }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
            Text("Graba tus beats en vertical").font(.system(size: 26, weight: .bold))
            Text("Upload-it graba la parte de la pantalla que elijas, con tu cámara encima y el sonido limpio de Ableton, y lo deja listo para Reels, Shorts y TikTok.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).font(.system(size: 14))
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Dos permisos").font(.system(size: 26, weight: .bold))
            Text("macOS te los pide una vez. Sin ellos Upload-it no puede ver la pantalla ni la cámara.")
                .foregroundStyle(.secondary).font(.system(size: 14))
            row(icon: "rectangle.dashed.badge.record", title: "Grabación de pantalla", ok: screenOK) {
                CGRequestScreenCaptureAccess()
                if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) }
            }
            row(icon: "camera", title: "Cámara", ok: cameraOK) {
                AVCaptureDevice.requestAccess(for: .video) { granted in DispatchQueue.main.async { cameraOK = granted } }
            }
            Text("Si macOS te pide volver a abrir Upload-it después de activar la grabación de pantalla, hazlo: la guía sigue donde la dejaste.")
                .font(.system(size: 12)).foregroundStyle(.tertiary)
        }
    }

    private var connect: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Conecta con Ableton").font(.system(size: 26, weight: .bold))
            Text("Abre tu proyecto y arrastra este icono a la pista Master de Ableton. Déjalo el último, detrás de tus efectos.")
                .foregroundStyle(.secondary).font(.system(size: 14))
            HStack(spacing: 14) {
                DeviceTile(url: deviceFolder.appendingPathComponent("Beat Uploader.amxd"))
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Beat Uploader").font(.system(size: 15, weight: .semibold))
                    Text("Arrástrame al Master").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            HStack(spacing: 10) {
                Circle().fill(ableton ? Color.green : Color.orange).frame(width: 9, height: 9)
                Text(ableton ? "Conectado con Ableton" : "Esperando a Ableton…").font(.system(size: 14, weight: .medium))
            }
            Text("Para no repetirlo en cada proyecto nuevo: en Ableton, Archivo › Guardar Live Set como predeterminado (con el Set vacío y el plugin puesto).")
                .font(.system(size: 12)).foregroundStyle(.tertiary)
            Button("¿No se deja arrastrar? Verlo en Finder") {
                let d = deviceFolder
                if FileManager.default.fileExists(atPath: d.path) { NSWorkspace.shared.activateFileViewerSelecting([d]) }
                else { NSWorkspace.shared.open(d.deletingLastPathComponent()) }
            }
            .buttonStyle(.link)
        }
    }

    private var deviceFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/Ableton/User Library/Presets/Audio Effects/Max Audio Effect/BeatUploader")
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Así se usa").font(.system(size: 26, weight: .bold))
            numbered(1, "Abre Upload-it o pulsa \(Prefs.shortcutLabel)", "Aparece la mini barra y la zona sobre la pantalla.")
            numbered(2, "Ajusta la zona y pulsa Grabar", "Tras la cuenta atrás, dale al play en Ableton.")
            numbered(3, "Pulsa Parar", "En la pastilla de abajo o en el dispositivo. Después publicas el clip.")
        }
    }

    private func row(icon: String, title: String, ok: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 22).foregroundStyle(.secondary)
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer()
            if ok {
                Label("Activado", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 13, weight: .medium))
            } else {
                Button("Dar permiso", action: action)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
    }

    private func numbered(_ n: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)").font(.system(size: 13, weight: .bold)).frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.1)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    private func refresh() {
        screenOK = CGPreflightScreenCaptureAccess()
        cameraOK = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if step == 2 { Task { ableton = await Server.base() != nil } }
    }
}

/// Icono del dispositivo que se arrastra a Ableton como si saliera del Finder.
private struct DeviceTile: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> DeviceDragView { DeviceDragView(url: url) }
    func updateNSView(_ view: DeviceDragView, context: Context) {}
}

private final class DeviceDragView: NSView, NSDraggingSource {
    private let url: URL

    init(url: URL) {
        self.url = url
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    private var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    override func draw(_ dirtyRect: NSRect) { icon.draw(in: bounds) }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard FileManager.default.fileExists(atPath: url.path) else { NSSound.beep(); return }
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(bounds, contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}

@MainActor
final class OnboardingWindow {
    private var window: NSWindow?
    var onClose: (() -> Void)?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: OnboardingView(onFinish: { [weak self] in self?.finish() },
                                                                   onStep: { [weak w] step in w?.level = step == 2 ? .floating : .normal }))
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        activateApp()
    }

    private func finish() {
        Prefs.onboarded = true
        window?.orderOut(nil)
        window = nil
        onClose?()
    }
}
