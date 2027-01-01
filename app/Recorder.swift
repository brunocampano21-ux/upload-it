import AppKit
@preconcurrency import AVFoundation
import CoreMedia
import ScreenCaptureKit

/// Graba la zona de la pantalla (ScreenCaptureKit) y la cámara (AVFoundation) en archivos temporales.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureFileOutputRecordingDelegate,
                      AVCaptureVideoDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "uploadit.screen")
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var screenURL: URL?
    private var started = false
    private var screenStart: Double = 0

    private var session: AVCaptureSession?
    private var movie: AVCaptureMovieFileOutput?
    private var camURL: URL?
    private var camStart: Double = 0
    private var camFinished: CheckedContinuation<Void, Never>?

    private var mic: MicCapture?
    private var mix: LiveMix?          // solo se toca desde «queue»

    /// Para enseñar la cámara mientras se graba. Se crea antes de empezar: engancharla después corta la grabación.
    private(set) var cameraPreview: AVCaptureVideoPreviewLayer?

    static func now() -> Double { Date().timeIntervalSince1970 * 1000 }

    static func cameras() -> [[String: Any]] {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera]
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
        return found.map { ["id": $0.uniqueID, "name": $0.localizedName] }
    }

    static func explain(_ error: Error) -> String {
        let text = error.localizedDescription
        let ns = error as NSError
        if ns.domain == SCStreamErrorDomain || text.lowercased().contains("declined") || text.lowercased().contains("tcc") {
            return "Upload-it necesita permiso de «Grabación de pantalla». Actívalo en Ajustes del Sistema › Privacidad y seguridad y vuelve a abrir la app."
        }
        return text
    }

    // MARK: empezar

    func start(displayID: CGDirectDisplayID, crop: CGRect, scale: CGFloat, camera: Bool, cameraID: String?,
               fps: Int, maxHeight: Int, live: LiveMix.Plan? = nil) async throws {
        _ = await stop()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw AppError("No encuentro la pantalla para grabar.")
        }
        let mine = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])

        let W = CGFloat(display.width), H = CGFloat(display.height)       // en puntos
        let source = CGRect(x: crop.minX * W, y: crop.minY * H, width: crop.width * W, height: crop.height * H).integral
        var pw = Int(source.width * scale), ph = Int(source.height * scale)
        let limit = maxHeight                                              // suficiente para el vídeo final
        if ph > limit { pw = pw * limit / ph; ph = limit }
        pw -= pw % 2; ph -= ph % 2

        let cfg = SCStreamConfiguration()
        cfg.sourceRect = source
        cfg.width = pw
        cfg.height = ph
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = true
        cfg.queueDepth = 6

        if let live {
            // Pantalla y cámara se juntan al vuelo: no hay archivos por separado.
            let m = try LiveMix(plan: live)
            queue.sync { mix = m }
            let s = SCStream(filter: filter, configuration: cfg, delegate: self)
            try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await s.startCapture()
            stream = s
            if camera { try await startCamera(id: cameraID, live: true) }
            queue.sync { m.start(on: queue) }
            return
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("uploadit-screen-\(Int(Self.now())).mp4")
        let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let bitrate = min(60_000_000, max(6_000_000, pw * ph * 6 * fps / 30))
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: pw,
            AVVideoHeightKey: ph,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps * 2,
            ],
        ]
        let inp = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        inp.expectsMediaDataInRealTime = true
        guard w.canAdd(inp) else { throw AppError("No se pudo preparar el vídeo.") }
        w.add(inp)
        guard w.startWriting() else { throw AppError("No se pudo crear el vídeo: \(w.error?.localizedDescription ?? "")") }
        queue.sync {
            writer = w; input = inp; screenURL = url; started = false; screenStart = 0
        }

        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s

        if camera { try await startCamera(id: cameraID) }
    }

    private func startCamera(id: String?, live: Bool = false) async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            throw AppError("Upload-it no tiene permiso para la cámara. Dáselo en Ajustes del Sistema › Privacidad y seguridad › Cámara.")
        }
        let device = id.flatMap { $0.isEmpty ? nil : AVCaptureDevice(uniqueID: $0) } ?? AVCaptureDevice.default(for: .video)
        guard let device else { throw AppError("No encuentro ninguna cámara.") }
        let s = AVCaptureSession()
        s.beginConfiguration()
        if s.canSetSessionPreset(.hd1280x720) { s.sessionPreset = .hd1280x720 }
        let input = try AVCaptureDeviceInput(device: device)
        guard s.canAddInput(input) else { throw AppError("No se pudo usar la cámara.") }
        s.addInput(input)
        let out = AVCaptureMovieFileOutput()
        if live {
            let data = AVCaptureVideoDataOutput()
            data.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            data.alwaysDiscardsLateVideoFrames = true
            data.setSampleBufferDelegate(self, queue: queue)
            guard s.canAddOutput(data) else { throw AppError("No se pudo grabar la cámara.") }
            s.addOutput(data)
        } else {
            guard s.canAddOutput(out) else { throw AppError("No se pudo grabar la cámara.") }
            s.addOutput(out)
        }
        s.commitConfiguration()
        let preview = AVCaptureVideoPreviewLayer(session: s)
        preview.videoGravity = .resizeAspectFill
        if let c = preview.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false       // igual que sale grabado
            c.isVideoMirrored = false
        }
        cameraPreview = preview
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning(); c.resume() }
        }
        if live { session = s; return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("uploadit-cam-\(Int(Self.now())).mov")
        camURL = url
        camStart = 0
        session = s
        movie = out
        out.startRecording(to: url, recordingDelegate: self)
    }

    // MARK: micrófono

    func startMic(id: String) async throws {
        let m = MicCapture()
        try await m.open(id: id)
        m.record(prefix: "uploadit-mic")
        mic = m
    }

    // MARK: fotogramas de la pantalla

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: raw), status == .complete else { return }
        if let mix { mix.screen = CMSampleBufferGetImageBuffer(sampleBuffer); return }
        guard let input, let writer else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if !started {
            writer.startSession(atSourceTime: pts)
            started = true
            // Hora real del primer fotograma, para cuadrarlo con el sonido del Máster y la cámara.
            let lag = CMTimeGetSeconds(CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), pts))
            screenStart = Self.now() - max(0, lag) * 1000
        }
        if input.isReadyForMoreMediaData { input.append(sampleBuffer) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("Upload-it: la captura se detuvo: \(error.localizedDescription)")
    }

    // MARK: cámara

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        mix?.camera = CMSampleBufferGetImageBuffer(sampleBuffer)
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        camStart = Self.now()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let c = camFinished
        camFinished = nil
        c?.resume()
    }

    // MARK: parar

    func stop() async -> [String: Any] {
        var result: [String: Any] = [:]
        if let m = mic {
            if let url = await m.finishRecording() { result["mic"] = ["path": url.path, "start": m.startedAt] }
            m.close()
            mic = nil
        }
        if let s = stream {
            try? await s.stopCapture()
            stream = nil
        }
        let finished: (URL, Double)? = await withCheckedContinuation { (c: CheckedContinuation<(URL, Double)?, Never>) in
            queue.async {
                guard let w = self.writer, let inp = self.input else { c.resume(returning: nil); return }
                self.writer = nil
                self.input = nil
                guard self.started, let url = self.screenURL else {
                    w.cancelWriting()
                    c.resume(returning: nil)
                    return
                }
                let start = self.screenStart
                // Alarga el vídeo hasta el momento de parar aunque la pantalla no cambiara al final.
                w.endSession(atSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
                inp.markAsFinished()
                w.finishWriting {
                    c.resume(returning: w.status == .completed ? (url, start) : nil)
                }
            }
        }
        if let (url, start) = finished { result["screen"] = ["path": url.path, "start": start] }

        let mixed: (LiveMix, Bool)? = await withCheckedContinuation { (c: CheckedContinuation<(LiveMix, Bool)?, Never>) in
            queue.async {
                guard let m = self.mix else { c.resume(returning: nil); return }
                self.mix = nil
                m.finish { ok in c.resume(returning: (m, ok)) }
            }
        }
        if let (m, ok) = mixed, ok {
            result["video"] = ["path": m.url.path, "start": m.startedAt]
            if m.cameraMissing { result["camMissing"] = true }
        }

        if let m = movie, m.isRecording {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                camFinished = c
                m.stopRecording()
            }
        }
        if let s = session {
            DispatchQueue.global(qos: .utility).async { s.stopRunning() }
        }
        if let url = camURL, camStart > 0, FileManager.default.fileExists(atPath: url.path) {
            result["cam"] = ["path": url.path, "start": camStart]
        }
        cameraPreview = nil
        session = nil
        movie = nil
        camURL = nil
        camStart = 0
        return result
    }
}

/// Capturas de la pantalla para la vista previa del panel.
@MainActor
final class Snapshotter {
    private var content: SCShareableContent?
    private var fetched = Date.distantPast

    func capture(displayID: CGDirectDisplayID) async throws -> [String: Any] {
        if content == nil || Date().timeIntervalSince(fetched) > 5 {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            fetched = Date()
        }
        guard let content, let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw AppError("No encuentro la pantalla.")
        }
        let mine = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
        let cfg = SCStreamConfiguration()
        let factor = min(1.0, 1440.0 / Double(display.width))
        cfg.width = Int(Double(display.width) * factor)
        cfg.height = Int(Double(display.height) * factor)
        cfg.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72]) else {
            throw AppError("No se pudo hacer la captura.")
        }
        return ["url": "data:image/jpeg;base64," + data.base64EncodedString(),
                "w": display.width, "h": display.height, "id": Int(display.displayID)]
    }
}
