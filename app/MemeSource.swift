import AppKit
@preconcurrency import AVFoundation
import CoreImage
import ImageIO

/// El meme que va en el hueco de la cámara mientras se graba: foto, GIF o vídeo, en bucle.
final class MemeSource {
    // Foto (un solo fotograma) o GIF.
    private var stills: [(image: CIImage, end: Double)] = []
    // Vídeo.
    private var asset: AVURLAsset?
    private var track: AVAssetTrack?
    private var reader: AVAssetReader?
    private var output: AVAssetReaderTrackOutput?
    private var orientation = CGImagePropertyOrientation.up
    private var length = 0.0
    private var loop = -1
    private var current: CIImage?
    private var next: (image: CIImage, time: Double)?

    init?(url: URL) async {
        if ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) {
            let a = AVURLAsset(url: url)
            guard let t = try? await a.loadTracks(withMediaType: .video).first,
                  let d = try? await a.load(.duration),
                  let m = try? await t.load(.preferredTransform) else { return nil }
            asset = a; track = t; length = d.seconds
            if m.a == 0 && m.b == 1 { orientation = .right }
            else if m.a == 0 && m.b == -1 { orientation = .left }
            else if m.a == -1 { orientation = .down }
            guard length > 0, image(at: 0) != nil else { return nil }
        } else {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let count = min(CGImageSourceGetCount(src), 300)
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                           kCGImageSourceCreateThumbnailWithTransform: true,   // respeta la orientación de la foto
                           kCGImageSourceThumbnailMaxPixelSize: count > 1 ? 640 : 1600] as CFDictionary   // los GIF, ligeros
            var end = 0.0
            for i in 0..<count {
                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, i, options) else { continue }
                let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
                let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                    ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                end += delay > 0.01 ? delay : 0.1
                stills.append((CIImage(cgImage: cg), end))
            }
            if stills.isEmpty { return nil }
        }
    }

    /// El fotograma que toca a los `time` segundos de grabación.
    func image(at time: Double) -> CIImage? {
        if let total = stills.last?.end {
            let t = time.truncatingRemainder(dividingBy: total)
            return (stills.first { t < $0.end } ?? stills.first)?.image
        }
        let turn = Int(time / length)
        if turn != loop { loop = turn; restart() }
        let t = time - Double(turn) * length
        while let n = next, n.time <= t {
            current = n.image
            next = read()
        }
        return current ?? next?.image
    }

    private func restart() {
        reader?.cancelReading()
        reader = nil; output = nil; next = nil
        guard let asset, let track, let r = try? AVAssetReader(asset: asset) else { return }
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        guard r.canAdd(o) else { return }
        r.add(o)
        guard r.startReading() else { return }
        reader = r; output = o
        next = read()
    }

    private func read() -> (image: CIImage, time: Double)? {
        guard let sample = output?.copyNextSampleBuffer(), let pixels = CMSampleBufferGetImageBuffer(sample) else { return nil }
        return (CIImage(cvPixelBuffer: pixels).oriented(orientation), CMSampleBufferGetPresentationTimeStamp(sample).seconds)
    }
}
