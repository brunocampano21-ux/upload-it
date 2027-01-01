import AppKit
import AVFoundation
import ImageIO
import ScreenCaptureKit

/// Vista previa de cómo quedará el vídeo: la zona elegida y la cámara, colocadas igual que en el montaje (clip.js).
@MainActor
final class PreviewController {
    struct Zone { let display: CGDirectDisplayID; let crop: CGRect; let screen: NSScreen; let frame: NSRect }

    private var panel: FloatingPanel?
    private let stage = CALayer()
    private let screenLayer = CALayer()
    private var cameraLayer: AVCaptureVideoPreviewLayer?
    private var session: AVCaptureSession?
    private var cameraKey = ""
    private var memeLayer: CALayer?
    private var memePlayer: AVQueuePlayer?
    private var memeLooper: AVPlayerLooper?
    private var memeKey = ""
    private let note = NSTextField(labelWithString: "")
    private var timer: Timer?
    private var busy = false
    private var zone: (() -> Zone?)?
    private let queue = DispatchQueue(label: "uploadit.preview.camera")

    var window: NSWindow? { panel }

    func show(zone: @escaping () -> Zone?) {
        self.zone = zone
        if panel == nil { build() }
        tick()
        panel?.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func hide() {
        timer?.invalidate(); timer = nil
        stopCamera()
        stopMeme()
        panel?.orderOut(nil)
        panel = nil
    }

    private func build() {
        let p = FloatingPanel(size: NSSize(width: 236, height: 420))
        p.isMovableByWindowBackground = true
        let bg = hudBackground(radius: 14)
        bg.frame = NSRect(x: 0, y: 0, width: 236, height: 420)
        let view = NSView(frame: bg.bounds)
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        stage.backgroundColor = NSColor.black.cgColor
        stage.cornerRadius = 8
        stage.masksToBounds = true
        screenLayer.contentsGravity = .resize
        stage.addSublayer(screenLayer)
        view.layer?.addSublayer(stage)
        note.font = .systemFont(ofSize: 11)
        note.textColor = NSColor(white: 1, alpha: 0.75)
        note.alignment = .center
        view.addSubview(note)
        bg.addSubview(view)
        p.contentView = bg
        panel = p
        cameraKey = ""
        memeKey = ""
    }

    private func tick() {
        guard let panel, let z = zone?() else { return }
        let out = Prefs.outSize
        let W = CGFloat(out.w), H = CGFloat(out.h)
        let layout = Prefs.layout
        let scale = min(300 / W, min(460, z.screen.visibleFrame.height * 0.55) / H)
        let size = NSSize(width: (W * scale).rounded(), height: (H * scale).rounded())
        let total = NSSize(width: max(size.width + 16, 180), height: size.height + 38)
        if panel.frame.size != total { place(panel, total, avoiding: z) }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.frame = CGRect(x: (total.width - size.width) / 2, y: 30, width: size.width, height: size.height)
        note.frame = NSRect(x: 4, y: 7, width: total.width - 8, height: 16)

        let camWanted = layout != "pantalla" && Prefs.camOn
        // Misma geometría que el montaje final.
        let topCam = layout == "arriba" && camWanted ? (H * 0.4 / 2).rounded() * 2 : 0
        screenLayer.frame = CGRect(x: 0, y: 0, width: size.width, height: (H - topCam) * scale)
        var camRect = CGRect.zero, radius: CGFloat = 0
        if camWanted && layout == "arriba" {
            camRect = CGRect(x: 0, y: (H - topCam) * scale, width: size.width, height: topCam * scale)
        } else if camWanted {
            let w = min(W * 0.3889, H * 0.29), h = w * 4 / 3, m = min(W, H) * 0.0444
            let tall = H / W >= 1.7
            let top = tall ? H * 0.09375 : m, bottom = tall ? H * 0.2083 : m
            let c = Prefs.corner
            let x = c.hasSuffix("i") ? m : W - m - w
            let y = c.hasPrefix("a") ? H - top - h : bottom          // las capas miden desde abajo
            camRect = CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)
            radius = w * 0.1048 * scale
        }
        let meme = camWanted ? Prefs.meme : ""
        updateCamera(wanted: camWanted && meme.isEmpty)
        updateMeme(meme)
        for layer in [cameraLayer as CALayer?, memeLayer] {
            layer?.frame = camRect
            layer?.cornerRadius = radius
        }
        CATransaction.commit()

        note.stringValue = !CGPreflightScreenCaptureAccess() ? "Falta el permiso de pantalla"
            : camWanted && meme.isEmpty && AVCaptureDevice.authorizationStatus(for: .video) != .authorized ? "Falta el permiso de cámara"
            : "Vista previa · \(Prefs.formatLabel)"
        snapshot(z)
    }

    /// A la derecha de la pantalla; a la izquierda si taparía la zona elegida.
    private func place(_ panel: NSPanel, _ size: NSSize, avoiding z: Zone) {
        let v = z.screen.visibleFrame
        var x = v.maxX - size.width - 16
        if z.frame.maxX > x && z.frame.minX > v.minX + size.width + 16 { x = v.minX + 16 }
        panel.setFrame(NSRect(x: x, y: v.midY - size.height / 2, width: size.width, height: size.height), display: true)
    }

    private func snapshot(_ z: Zone) {
        guard !busy, CGPreflightScreenCaptureAccess() else { return }
        busy = true
        let target = screenLayer.frame.size
        Task { @MainActor in
            defer { busy = false }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let display = content.displays.first(where: { $0.displayID == z.display }) else { return }
            let mine = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            let dw = CGFloat(display.width), dh = CGFloat(display.height)
            cfg.sourceRect = CGRect(x: z.crop.minX * dw, y: z.crop.minY * dh, width: z.crop.width * dw, height: z.crop.height * dh).integral
            cfg.width = max(2, Int(target.width * 2))
            cfg.height = max(2, Int(target.height * 2))
            cfg.showsCursor = true
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                screenLayer.contents = image
                CATransaction.commit()
            }
        }
    }

    private func updateMeme(_ path: String) {
        guard path != memeKey else { return }
        stopMeme()
        memeKey = path
        guard !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path)
        let layer: CALayer
        if ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) {
            let player = AVQueuePlayer()
            player.isMuted = true
            memeLooper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            let video = AVPlayerLayer(player: player)
            video.videoGravity = .resizeAspectFill
            memePlayer = player
            layer = video
            player.play()
        } else {
            layer = CALayer()
            layer.contentsGravity = .resizeAspectFill
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                let frames = (0..<CGImageSourceGetCount(source)).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil) }
                layer.contents = frames.first
                if frames.count > 1 {                              // GIF animado
                    let anim = CAKeyframeAnimation(keyPath: "contents")
                    anim.values = frames
                    anim.calculationMode = .discrete
                    anim.duration = Double(frames.count) * 0.1
                    anim.repeatCount = .infinity
                    layer.add(anim, forKey: "gif")
                }
            }
        }
        layer.masksToBounds = true
        stage.addSublayer(layer)
        memeLayer = layer
    }

    private func stopMeme() {
        memePlayer?.pause()
        memeLooper = nil
        memePlayer = nil
        memeLayer?.removeFromSuperlayer()
        memeLayer = nil
        memeKey = ""
    }

    private func updateCamera(wanted: Bool) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if wanted && status == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { _ in } }
        let key = wanted && status == .authorized ? "on:" + Prefs.camID : ""
        guard key != cameraKey else { return }
        stopCamera()
        cameraKey = key
        guard !key.isEmpty,
              let device = (Prefs.camID.isEmpty ? nil : AVCaptureDevice(uniqueID: Prefs.camID)) ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        let s = AVCaptureSession()
        guard s.canAddInput(input) else { return }
        s.addInput(input)
        let layer = AVCaptureVideoPreviewLayer(session: s)
        layer.videoGravity = .resizeAspectFill
        layer.masksToBounds = true
        if let c = layer.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false       // igual que sale grabado
            c.isVideoMirrored = false
        }
        stage.addSublayer(layer)
        cameraLayer = layer
        session = s
        queue.async { s.startRunning() }
    }

    private func stopCamera() {
        cameraLayer?.removeFromSuperlayer()
        cameraLayer = nil
        if let s = session { queue.async { s.stopRunning() } }
        session = nil
        cameraKey = ""
    }
}
