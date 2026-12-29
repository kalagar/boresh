import AVFoundation
import Vision

/// Where the face is across one clip, so the zoomed frame can follow it.
struct FaceTrack: Codable, Equatable, Sendable {
    static let step = 0.2
    let start: Double
    /// Face centre from 0 (left edge) to 1 (right edge), one every `step` seconds.
    let centres: [Double]

    func centre(at time: Double) -> Double {
        guard !centres.isEmpty else { return 0.5 }
        let position = min(max((time - start) / Self.step, 0), Double(centres.count - 1))
        let low = Int(position)
        let high = min(low + 1, centres.count - 1)
        return centres[low] + (centres[high] - centres[low]) * (position - Double(low))
    }

    /// The pan (-1...1) that puts the face in the middle, as far as the frame allows.
    func pan(at time: Double, zoom: Double, videoAspect: CGFloat, canvas: CGSize) -> Double {
        let fitted = min(canvas.width, canvas.height * videoAspect)
        let width = fitted * VerticalExport.zoomScale(zoom, videoAspect: videoAspect)
        let overflow = width - canvas.width
        guard overflow > 0 else { return 0 }
        return min(max((centre(at: time) - 0.5) * width / (overflow / 2), -1), 1)
    }

    /// Fills frames with no face, ignores small movements, then eases the rest
    /// forwards and backwards so the camera neither jitters nor lags.
    static func smooth(_ found: [Double?]) -> [Double] {
        guard var held = found.compactMap({ $0 }).first else { return [] }
        let still = found.map { x -> Double in
            if let x, abs(x - held) > 0.025 { held = x }
            return held
        }
        func ease(_ values: [Double]) -> [Double] {
            var last = values[0]
            return values.map { last += ($0 - last) * 0.35; return last }
        }
        return ease(ease(still).reversed()).reversed()
    }

    /// Looks for the largest face every `step` seconds. Nil when there is none.
    static func find(in url: URL, from start: Double, to end: Double) async throws -> FaceTrack? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        let times = stride(from: start, to: end, by: step).map { CMTime(seconds: $0, preferredTimescale: 600) }

        var found: [Double?] = []
        for await result in generator.images(for: times) {
            try Task.checkCancellation()
            guard let image = try? result.image else {
                found.append(nil)
                continue
            }
            let request = VNDetectFaceRectanglesRequest()
            try VNImageRequestHandler(cgImage: image).perform([request])
            let face = request.results?.max { $0.boundingBox.width < $1.boundingBox.width }
            found.append(face.map { Double($0.boundingBox.midX) })
        }
        let centres = smooth(found)
        return centres.isEmpty ? nil : FaceTrack(start: start, centres: centres)
    }
}
