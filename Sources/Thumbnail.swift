import AVFoundation
import CoreImage

/// The thumbnail pictures: the frame Codex starts from and the file kept for a clip.
enum Thumbnail {
    /// Where finished thumbnails live, so they are still there after a restart.
    static let folder = URL.applicationSupportDirectory.appending(path: "Boresh/thumbnails")

    static func url(_ name: String) -> URL { folder.appending(path: name) }

    /// The video's picture at `time`, upright, as JPEG.
    static func frame(of video: URL, at time: Double) async throws -> Data {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)
        let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        return try jpeg(CIImage(cgImage: image))
    }

    /// Codex's picture cropped about its centre to exactly 1080x1920, as JPEG.
    /// JPEG keeps it under YouTube's 2 MB thumbnail limit.
    static func finish(_ data: Data) throws -> Data {
        guard let image = CIImage(data: data), !image.extent.isEmpty else {
            throw BoreshError("Codex did not return a picture.")
        }
        let size = VerticalExport.size
        let scale = max(size.width / image.extent.width, size.height / image.extent.height)
        let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
        let crop = CGRect(x: scaled.extent.midX - size.width / 2, y: scaled.extent.midY - size.height / 2,
                          width: size.width, height: size.height)
        return try jpeg(scaled.cropped(to: crop))
    }

    /// Stores a new thumbnail and returns its file name.
    static func store(_ data: Data) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A new name each time, so views notice the picture changed.
        let name = "\(UUID().uuidString).jpg"
        try data.write(to: url(name), options: .atomic)
        return name
    }

    /// Removes pictures no clip uses any more.
    static func prune(keeping names: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !names.contains(file) {
            try? FileManager.default.removeItem(at: url(file))
        }
    }

    private static func jpeg(_ image: CIImage) throws -> Data {
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let data = CIContext().jpegRepresentation(of: image, colorSpace: space, options: [quality: 0.9])
        else { throw BoreshError("The picture could not be saved.") }
        return data
    }
}
