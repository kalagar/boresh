@preconcurrency import AVFoundation
import CoreImage

enum VerticalExport {
    static let size = CGSize(width: 1080, height: 1920)

    /// How much to enlarge a frame that already fits the canvas. `zoom` runs
    /// from 0 (fits) to 1 (covers); the preview and the export both use this.
    static func zoomScale(_ zoom: Double, videoAspect: CGFloat) -> CGFloat {
        let canvasAspect = size.width / size.height
        let cover = max(videoAspect / canvasAspect, canvasAspect / videoAspect)
        return 1 + (cover - 1) * min(max(zoom, 0), 1)
    }

    /// How far to shift the enlarged frame sideways on a canvas of `canvas`
    /// size. Zero while the frame is no wider than the canvas.
    static func panOffset(_ pan: Double, zoom: Double, videoAspect: CGFloat, canvas: CGSize) -> CGFloat {
        let fitted = min(canvas.width, canvas.height * videoAspect)
        let overflow = max(fitted * zoomScale(zoom, videoAspect: videoAspect) - canvas.width, 0)
        return -min(max(pan, -1), 1) * overflow / 2
    }

    /// Writes `start..<end` of `source` as 1080x1920 MP4: the frame, centred
    /// over a blurred, zoomed copy of itself.
    static func export(source: URL, start: Double, end: Double, zoom: Double = 0, pan: Double = 0,
                       captions: [Caption] = [], face: FaceTrack? = nil,
                       audioTrack: CMPersistentTrackID? = nil, to destination: URL,
                       progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let asset = try await AudioTrack.asset(source, only: audioTrack)
        let composition = try await AVMutableVideoComposition.videoComposition(
            with: asset,
            applyingCIFiltersWithHandler: { request in
                // Composition time is the time in the source video.
                let time = request.compositionTime.seconds
                let source = request.sourceImage.extent
                let followed = face?.pan(at: time, zoom: zoom, videoAspect: source.width / source.height, canvas: size)
                var picture = frame(request.sourceImage, zoom: zoom, pan: followed ?? pan)
                if let caption = captions.last(where: { $0.start <= time && time < $0.end }) {
                    picture = caption.image(at: time).composited(over: picture)
                }
                request.finish(with: picture, context: nil)
            })
        composition.renderSize = size

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality)
        else { throw BoreshError("This video cannot be exported.") }
        session.videoComposition = composition
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: CMTime(seconds: end, preferredTimescale: 600))

        // Export beside the target first, so a failure keeps the old file.
        let partial = destination.deletingLastPathComponent()
            .appending(path: ".boresh-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: partial) }
        let states = session.states(updateInterval: 0.1)
        let watch = Task {
            for await state in states {
                if case .exporting(let done) = state { progress?(done.fractionCompleted) }
            }
        }
        defer { watch.cancel() }
        try await session.export(to: partial, as: .mp4)
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: partial)
        } else {
            try FileManager.default.moveItem(at: partial, to: destination)
        }
    }

    private static func frame(_ image: CIImage, zoom: Double, pan: Double) -> CIImage {
        let canvas = CGRect(origin: .zero, size: size)
        let source = image.extent

        func scaled(_ scale: CGFloat) -> CIImage {
            image
                .transformed(by: .init(translationX: -source.midX, y: -source.midY))
                .transformed(by: .init(scaleX: scale, y: scale))
                .transformed(by: .init(translationX: canvas.midX, y: canvas.midY))
        }

        let fill = max(size.width / source.width, size.height / source.height)
        let fit = min(size.width / source.width, size.height / source.height)
        // As designed: zoomed 1.5x past filling, heavily blurred and dimmed to 55%.
        let dim = CIVector(x: 0.55, y: 0, z: 0, w: 0)
        let background = scaled(fill * 1.5).clampedToExtent()
            .applyingGaussianBlur(sigma: 100)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": dim,
                "inputGVector": CIVector(x: 0, y: dim.x, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: dim.x, w: 0),
            ])
            .cropped(to: canvas)
        let aspect = source.width / source.height
        let offset = panOffset(pan, zoom: zoom, videoAspect: aspect, canvas: size)
        return scaled(fit * zoomScale(zoom, videoAspect: aspect))
            .transformed(by: .init(translationX: offset, y: 0))
            .composited(over: background)
            .cropped(to: canvas)
    }
}
