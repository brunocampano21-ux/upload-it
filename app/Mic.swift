import AppKit
@preconcurrency import AVFoundation
import SwiftUI

/// Micrófono elegido: graba, mide el nivel y sirve para la prueba.
final class MicCapture: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioFileOutput()
    private(set) var startedAt: Double = 0
    private var finished: CheckedContinuation<Void, Never>?
    private var url: URL?

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
    }

    static func allowed() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw AppError("Upload-it no tiene permiso para el micrófono. Dáselo en Ajustes del Sistema › Privacidad y seguridad › Micrófono.")
        }
    }

    /// Abre el micrófono (el del Mac si el elegido ya no está conectado).
    func open(id: String) async throws {
        try await Self.allowed()
        let device = (id.isEmpty ? nil : AVCaptureDevice(uniqueID: id)) ?? AVCaptureDevice.default(for: .audio)
        guard let device else { throw AppError("No encuentro ningún micrófono.") }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw AppError("No se pudo usar ese micrófono.")
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning(); c.resume() }
        }
    }

    /// Nivel de entrada de 0 a 1.
    var level: Double {
        guard let db = output.connections.first?.audioChannels.map({ $0.averagePowerLevel }).max() else { return 0 }
        return max(0, min(1, (Double(db) + 60) / 60))
    }

    func record(prefix: String) {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(Int(Recorder.now())).m4a")
        url = u
        startedAt = Recorder.now()
        output.startRecording(to: u, outputFileType: .m4a, recordingDelegate: self)
    }

    func finishRecording() async -> URL? {
        guard let url, output.isRecording else { return nil }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            finished = c
            output.stopRecording()
        }
        self.url = nil
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func close() {
        DispatchQueue.global(qos: .utility).async { self.session.stopRunning() }
    }

    func fileOutput(_ o: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        startedAt = Recorder.now()
    }

    func fileOutput(_ o: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let c = finished
        finished = nil
        c?.resume()
    }
}

/// Elegir micrófono y comprobar que se oye.
@MainActor
final class MicModel: ObservableObject {
    @Published var selected = Prefs.mic ? Prefs.micID : "none"
    @Published var level = 0.0
    @Published var status = ""
    @Published var busy = false
    let devices = MicCapture.devices()
    private var mic: MicCapture?
    private var timer: Timer?
    private var player: AVPlayer?

    func choose(_ id: String) {
        selected = id
        Prefs.d.set(id != "none", forKey: "mic")
        if id != "none" { Prefs.d.set(id, forKey: "micID") }
        Task { await listen() }
    }

    func listen() async {
        stop()
        status = ""
        guard selected != "none" else { return }
        let m = MicCapture()
        do { try await m.open(id: selected) } catch { status = error.localizedDescription; return }
        mic = m
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.level = self?.mic?.level ?? 0 }
        }
    }

    func test() async {
        guard let mic, !busy else { return }
        busy = true
        player = nil
        status = "Habla ahora…"
        mic.record(prefix: "uploadit-prueba")
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        if let url = await mic.finishRecording() {
            status = "Así se te oye"
            let p = AVPlayer(url: url)
            player = p
            p.play()
        } else {
            status = "No se ha grabado nada. Prueba con otro micrófono."
        }
        busy = false
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        mic?.close()
        mic = nil
        level = 0
    }
}

struct MicView: View {
    @ObservedObject var model: MicModel
    var done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Micrófono").font(.system(size: 20, weight: .bold))
            Picker("", selection: Binding(get: { model.selected }, set: { model.choose($0) })) {
                Text("Sin micrófono").tag("none")
                Text("El predeterminado del Mac").tag("")
                ForEach(model.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            if model.selected != "none" {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1))
                        Capsule().fill(Color.green).frame(width: g.size.width * model.level)
                    }
                }
                .frame(height: 8)
                HStack {
                    Button("Grabar 3 segundos y escuchar") { Task { await model.test() } }.disabled(model.busy)
                    Text(model.status).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Text("Usa auriculares para que no se cuele el beat de los altavoces.")
                    .font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            HStack { Spacer(); Button("Listo", action: done).keyboardShortcut(.defaultAction) }
        }
        .padding(24)
        .frame(width: 400)
        .preferredColorScheme(.dark)
    }
}

@MainActor
final class MicWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = MicModel()
    var onClose: (() -> Void)?

    func show() {
        let w = NSWindow(contentViewController: NSHostingController(rootView: MicView(model: model, done: { [weak self] in self?.close() })))
        w.styleMask = [.titled, .closable]
        w.title = "Micrófono"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(calibratedWhite: 0.09, alpha: 1)
        w.level = .floating
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
        activateApp()
        w.makeKeyAndOrderFront(nil)
        Task { await model.listen() }
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        model.stop()
        onClose?()
    }
}
