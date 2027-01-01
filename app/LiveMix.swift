import AppKit
@preconcurrency import AVFoundation
import CoreImage
import CoreMedia

/// Junta pantalla y cámara mientras se graba, para que al parar solo falte el sonido.
/// Todo se usa desde la misma cola (la de Recorder).
final class LiveMix {
    struct Plan {
        let width: Int, height: Int, fps: Int, bitrate: Int
        let layout: String, corner: String
        let camera: Bool            // hay algo en el hueco de la cámara (tú o un meme)
        var meme: MemeSource?
    }

    let plan: Plan
    let url: URL
    private(set) var startedAt: Double = 0
    private(set) var cameraMissing = false
    var screen: CVPixelBuffer?
    var camera: CVPixelBuffer?

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let context = CIContext(options: [.workingColorSpace: NSNull()])
    private var timer: DispatchSourceTimer?
    private var waiting = 0
    private var lastTime = CMTime.invalid
    private var startTime = CMTime.invalid

    // Mismas medidas que la vista previa y el montaje (clip.js).
    private let screenRect: CGRect
    private let cameraRect: CGRect
    private let mask: CIImage?

    init(plan: Plan) throws {
        self.plan = plan
        url = FileManager.default.temporaryDirectory.appendingPathComponent("uploadit-video-\(Int(Recorder.now())).mp4")
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: plan.width,
            AVVideoHeightKey: plan.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: plan.bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: plan.fps,
                AVVideoMaxKeyFrameIntervalKey: plan.fps * 2,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: plan.width,
            kCVPixelBufferHeightKey as String: plan.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        guard writer.canAdd(input) else { throw AppError("No se pudo preparar el vídeo.") }
        writer.add(input)
        guard writer.startWriting() else { throw AppError("No se pudo crear el vídeo: \(writer.error?.localizedDescription ?? "")") }

        let W = CGFloat(plan.width), H = CGFloat(plan.height)
        func even(_ v: CGFloat) -> CGFloat { max(2, (v / 2).rounded() * 2) }
        let full = CGRect(x: 0, y: 0, width: W, height: H)
        if plan.camera && plan.layout == "arriba" {
            let top = even(H * 0.4)
            screenRect = CGRect(x: 0, y: 0, width: W, height: H - top)       // Core Image mide desde abajo
            cameraRect = CGRect(x: 0, y: H - top, width: W, height: top)
            mask = nil
        } else if plan.camera {
            let w = even(min(W * 0.3889, H * 0.29)), h = even(w * 4 / 3)
            let m = even(min(W, H) * 0.0444)
            let tall = H / W >= 1.7
            let top = tall ? even(H * 0.09375) : m, bottom = tall ? even(H * 0.2083) : m
            let x = plan.corner.hasSuffix("i") ? m : W - m - w
            let y = plan.corner.hasPrefix("a") ? H - top - h : bottom
            screenRect = full
            cameraRect = CGRect(x: x, y: y, width: w, height: h)
            let shape = CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
                "inputExtent": CIVector(cgRect: cameraRect),
                "inputRadius": (w * 0.1048).rounded(),
                "inputColor": CIColor.white,
            ])
            mask = shape?.outputImage
        } else {
            screenRect = full
            cameraRect = .zero
            mask = nil
        }
    }

    /// Un fotograma cada 1/fps, aunque la pantalla no cambie (la cámara sí se mueve).
    func start(on queue: DispatchQueue) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1.0 / Double(plan.fps), leeway: .milliseconds(2))
        t.setEventHandler { [weak self] in self?.frame() }
        t.resume()
        timer = t
    }

    private func fill(_ image: CIImage, _ rect: CGRect) -> CIImage {
        let e = image.extent
        let k = max(rect.width / e.width, rect.height / e.height)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let s = scaled.extent
        return scaled.transformed(by: CGAffineTransform(translationX: rect.midX - s.midX, y: rect.midY - s.midY)).cropped(to: rect)
    }

    private func frame() {
        guard let screen else { return }
        if plan.camera && plan.meme == nil && camera == nil && startedAt == 0 {
            waiting += 1
            if waiting < plan.fps * 3 { return }        // la cámara tarda un poco en arrancar
        }
        guard input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool else { return }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let out else { return }

        let full = CGRect(x: 0, y: 0, width: plan.width, height: plan.height)
        var image = fill(CIImage(cvPixelBuffer: screen), screenRect).composited(over: CIImage(color: CIColor.black).cropped(to: full))
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        var overlay: CIImage?
        if let meme = plan.meme {
            let elapsed = startTime.isValid ? CMTimeGetSeconds(CMTimeSubtract(now, startTime)) : 0
            overlay = meme.image(at: elapsed)
        } else if let camera {
            overlay = CIImage(cvPixelBuffer: camera)
        }
        if plan.camera, let overlay {
            // El fondo negro es para los PNG con transparencia.
            let cam = fill(overlay, cameraRect).composited(over: CIImage(color: CIColor.black).cropped(to: cameraRect))
            if let mask {
                image = cam.applyingFilter("CIBlendWithAlphaMask", parameters: [
                    kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: mask,
                ])
            } else {
                image = cam.composited(over: image)
            }
        }
        context.render(image, to: out, bounds: full, colorSpace: nil)

        if startedAt == 0 {
            writer.startSession(atSourceTime: now)
            startTime = now
            startedAt = Recorder.now()
            cameraMissing = plan.camera && plan.meme == nil && camera == nil
        }
        if adaptor.append(out, withPresentationTime: now) { lastTime = now }
    }

    func finish(_ done: @escaping (Bool) -> Void) {
        timer?.cancel()
        timer = nil
        screen = nil
        camera = nil
        guard lastTime.isValid else { writer.cancelWriting(); done(false); return }
        writer.endSession(atSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
        input.markAsFinished()
        let w = writer
        w.finishWriting { done(w.status == .completed) }
    }
}
