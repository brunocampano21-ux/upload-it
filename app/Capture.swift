import AppKit

/// La herramienta de captura: mini barra como la de Mayús+Cmd+5, zona sobre la pantalla,
/// cuenta atrás, grabación con su pastilla de «Parar», y entrega del clip al panel para publicarlo.
@MainActor
final class CaptureController: NSObject {
    enum State { case idle, choosing, recording, finishing }
    var state: State = .idle

    var overlays: [(window: NSWindow, view: SelectionView)] = []
    var toolbar: FloatingPanel?
    var layoutButtons: [NSButton] = []
    var optionsButton: NSButton?
    var formatButton: NSButton?
    var previewButton: NSButton?
    let preview = PreviewController()
    var pill: FloatingPanel?
    var pillTime: NSTextField?
    var pillTimer: Timer?
    let frame = FrameOverlay()
    let recorder = Recorder()
    var startedAt = Date()
    var watch: Timer?
    var layout = Prefs.layout
    var memeUsed = ""
    var cameraWanted = false
    var memeWindow: MemeWindow?
    var micWindow: MicWindow?
    let bubble = CameraBubble()
    let escKey = HotKey(id: 2)
    var toolbarHidden = false

    // MARK: entrada

    func hotkey() {
        switch state {
        case .idle: showTool()
        case .choosing: record()
        case .recording: Task { await finish() }
        case .finishing: break
        }
    }

    func showTool() {
        guard state == .idle else { return }
        state = .choosing
        layout = Prefs.layout
        AppDelegate.shared?.hidePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.buildTool() }
    }

    func closeTool() {
        memeWindow?.onClose = nil
        memeWindow?.close()
        memeWindow = nil
        micWindow?.onClose = nil
        micWindow?.close()
        micWindow = nil
        overlays.forEach { $0.window.orderOut(nil) }
        overlays.removeAll()
        toolbar?.orderOut(nil)
        toolbar = nil
        toolbarHidden = false
        preview.hide()
        if state == .choosing { state = .idle }
    }

    // MARK: grabar

    func record() {
        guard state == .choosing, memeWindow == nil, micWindow == nil else { return }
        guard let sel = overlays.first(where: { $0.view.selection != nil }), let s = sel.view.selection,
              let screen = sel.window.screen else { NSSound.beep(); return }
        let b = sel.view.bounds
        let crop = CGRect(x: s.minX / b.width, y: (b.height - s.maxY) / b.height, width: s.width / b.width, height: s.height / b.height)
        let id = sel.view.displayID
        Prefs.lastZone = (crop, id)
        let f = screen.frame
        let zone = NSRect(x: f.minX + s.minX, y: f.minY + s.minY, width: s.width, height: s.height)
        let scale = screen.backingScaleFactor
        let lay = layout
        closeTool()
        state = .finishing   // bloquea mientras arranca
        Task { await start(crop: crop, display: id, zone: zone, scale: scale, layout: lay) }
    }

    func start(crop: CGRect, display: CGDirectDisplayID, zone: NSRect, scale: CGFloat, layout: String) async {
        guard await Server.base() != nil else {
            state = .idle
            alert("Abre Ableton", "Upload-it graba el sonido y monta los vídeos con el dispositivo que tienes en el Master. Abre tu proyecto en Ableton y vuelve a intentarlo.")
            return
        }
        focusAbleton()
        // Esc corta la cuenta atrás. Solo mientras dura, para no quitarle la tecla a Ableton.
        if Prefs.countdown { escKey.register(key: 53, mods: 0) { [weak self] in Task { @MainActor in self?.frame.cancel() } } }
        let go = await frame.show(around: zone, countdown: Prefs.countdown ? 3 : 0)
        escKey.unregister()
        guard go else {
            state = .idle
            showTool()
            return
        }
        let overlayOn = layout != "pantalla" && Prefs.camOn
        memeUsed = overlayOn ? Prefs.meme : ""
        let camOn = overlayOn && memeUsed.isEmpty
        cameraWanted = camOn
        do {
            try await Server.post("api/clip/start", ["audio": Prefs.audio])
            // Pantalla y cámara (o meme) salen juntas mientras grabas. Si el meme no se puede leer, se monta al final.
            var live: LiveMix.Plan?
            let meme = Prefs.liveMix && !memeUsed.isEmpty ? await MemeSource(url: URL(fileURLWithPath: memeUsed)) : nil
            if Prefs.liveMix && (memeUsed.isEmpty || meme != nil) {
                let out = Prefs.outSize, fps = Prefs.fps
                let auto = min(30, max(6, 12 * Double(out.w * out.h) * (fps == 60 ? 1.5 : 1) / (1080 * 1920)))
                let mbps = Prefs.mbps > 0 ? Double(Prefs.mbps) : auto
                live = LiveMix.Plan(width: out.w, height: out.h, fps: fps, bitrate: Int(mbps * 1_000_000),
                                    layout: layout, corner: Prefs.corner, camera: overlayOn, meme: meme)
            }
            try await recorder.start(displayID: display, crop: crop, scale: scale, camera: camOn, cameraID: Prefs.camID,
                                     fps: Prefs.fps, maxHeight: max(2400, Prefs.outSize.h), live: live)
            if Prefs.mic { try await recorder.startMic(id: Prefs.micID) }
        } catch {
            frame.hide()
            _ = await recorder.stop()
            _ = try? await Server.post("api/clip/cancel")
            state = .idle
            alert("No se pudo empezar a grabar", Recorder.explain(error))
            return
        }
        self.layout = layout
        startedAt = Date()
        state = .recording
        showPill(near: zone)
        if let l = recorder.cameraPreview { bubble.show(layer: l, zone: zone, layout: layout) }
        // «Parar» en el dispositivo de Ableton también termina la grabación.
        watch = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state == .recording,
                      let st = try? await Server.state(), (st["stopRequested"] as? Bool) == true else { return }
                await self.finish()
            }
        }
    }

    func showPill(near zone: NSRect) {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = 5
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 10).isActive = true
        let time = NSTextField(labelWithString: "0:00")
        time.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        time.textColor = .white
        pillTime = time
        let stop = ToolButton(title: "Parar", target: self, action: #selector(stopPressed))
        stop.bezelStyle = .rounded
        stop.font = .systemFont(ofSize: 13, weight: .semibold)
        let trash = ToolButton(image: NSImage(systemSymbolName: "trash", accessibilityDescription: "Descartar") ?? NSImage(),
                               target: self, action: #selector(discardPressed))
        trash.isBordered = false
        trash.contentTintColor = NSColor(white: 1, alpha: 0.7)
        trash.toolTip = "Descartar esta grabación y empezar otra"
        let stack = NSStackView(views: [dot, time, stop, trash])
        stack.spacing = 10
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 7, left: 14, bottom: 7, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let bg = hudBackground(radius: 19)
        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor), stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor), stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
        ])
        let size = stack.fittingSize
        let p = FloatingPanel(size: size)
        p.level = .statusBar
        bg.frame = NSRect(origin: .zero, size: size)
        p.contentView = bg
        let screen = NSScreen.screens.first { $0.frame.intersects(zone) } ?? NSScreen.main
        if let f = screen?.visibleFrame { p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 24)) }
        p.orderFrontRegardless()
        pill = p
        pillTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let t = Int(Date().timeIntervalSince(self.startedAt))
                self.pillTime?.stringValue = "\(t / 60):" + String(format: "%02d", t % 60)
            }
        }
    }

    @objc func stopPressed() { Task { await finish() } }
    @objc func discardPressed() { Task { await discard() } }

    func endRecordingUI() {
        watch?.invalidate(); watch = nil
        pillTimer?.invalidate(); pillTimer = nil
        pill?.orderOut(nil); pill = nil
        bubble.hide()
        frame.hide()
    }

    /// Tira la grabación en marcha sin montar nada y vuelve a la mini barra.
    func discard() async {
        guard state == .recording else { return }
        state = .finishing
        endRecordingUI()
        let files = await recorder.stop()
        for item in files.values {
            if let path = (item as? [String: Any])?["path"] as? String { try? FileManager.default.removeItem(atPath: path) }
        }
        _ = try? await Server.post("api/clip/cancel")
        state = .idle
        showTool()
    }

    func finish() async {
        guard state == .recording else { return }
        state = .finishing
        endRecordingUI()
        let duration = Date().timeIntervalSince(startedAt)
        // El panel sale ya, mientras se monta el vídeo.
        AppDelegate.shared?.showPanel(path: "clip")
        do {
            try await Server.post("api/clip/stop")
            let r = await recorder.stop()
            let video = r["video"] as? [String: Any]
            guard let main = video ?? (r["screen"] as? [String: Any]) else {
                throw AppError("No se grabó la pantalla. Revisa el permiso de «Grabación de pantalla» de Upload-it.")
            }
            try await Server.post("api/clip/local", ["kind": video == nil ? "screen" : "video",
                                                     "path": main["path"] ?? "", "start": main["start"] ?? 0])
            if let cam = r["cam"] as? [String: Any] {
                try await Server.post("api/clip/local", ["kind": "cam", "path": cam["path"] ?? "", "start": cam["start"] ?? 0])
            }
            if let mic = r["mic"] as? [String: Any] {
                try await Server.post("api/clip/local", ["kind": "mic", "path": mic["path"] ?? "", "start": mic["start"] ?? 0])
            }
            if !memeUsed.isEmpty && video == nil {
                // Se pasa una copia temporal, como la pantalla y la cámara.
                let src = URL(fileURLWithPath: memeUsed)
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("uploadit-meme-\(Int(Recorder.now())).\(src.pathExtension.lowercased())")
                try FileManager.default.copyItem(at: src, to: copy)
                try await Server.post("api/clip/local", ["kind": "meme", "path": copy.path, "start": 0])
            }
            let out = Prefs.outSize
            try await Server.post("api/clip/render", ["crop": ["x": 0, "y": 0, "w": 1, "h": 1], "layout": layout,
                                                      "size": ["w": out.w, "h": out.h], "fps": Prefs.fps, "mbps": Prefs.mbps,
                                                      "corner": Prefs.corner, "duration": duration])
            state = .idle
            if cameraWanted && (video == nil ? r["cam"] == nil : r["camMissing"] != nil) {
                alert("La cámara no se ha grabado", "El vídeo ha salido solo con la pantalla. Comprueba que ninguna otra app esté usando la cámara y vuelve a grabar.")
            }
        } catch {
            state = .idle
            alert("No se pudo guardar el clip", Recorder.explain(error))
        }
    }

    func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        activateApp()
        a.runModal()
    }
}
