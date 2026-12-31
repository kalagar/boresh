import AVFoundation
import CoreImage

/// The thumbnail pictures: the frame Codex starts from and the file kept for a clip.
enum Thumbnail {
    /// Where thumbnails lived before each project kept its own.
    static let oldFolder = URL.applicationSupportDirectory.appending(path: "Boresh/thumbnails")

    /// Your portrait (`portrait.png`) and brand guides (`*.md`) for thumbnails.
    /// Outside the app and the repository; the files may be links to your originals.
    static let brandFolder = URL.applicationSupportDirectory.appending(path: "Boresh/brand")

    /// Copies the brand files into `dir` and returns their names, none without a folder.
    /// A portrait alone or guides alone, or a broken link, is an error rather than
    /// a thumbnail that is quietly off brand.
    static func copyBrand(from folder: URL = brandFolder, to dir: URL) throws -> [String] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0 == "portrait.png" || $0.hasSuffix(".md") }
            .sorted()
        guard names.contains("portrait.png"), names.count > 1 else {
            throw BoreshError("\(folder.path) needs portrait.png and at least one .md brand guide.")
        }
        for name in names {
            // Read and write, because copying a link would copy only the link.
            try Data(contentsOf: folder.appending(path: name)).write(to: dir.appending(path: name))
        }
        return names
    }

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
        try jpeg(cover(data))
    }

    /// One is picked for each drawing: left to itself, Codex repeats the portrait's pose.
    /// Only the head turn and the hands: an expression here would change the face.
    static let poses = [
        "head and eyes straight to the viewer, one hand pointing up at the title",
        "head and eyes straight to the viewer, chin resting on one hand",
        "head and eyes straight to the viewer, both palms open in a shrug",
        "head and eyes straight to the viewer, arms crossed",
        "head and eyes straight to the viewer, one index finger raised",
        "head and eyes straight to the viewer, one thumb up",
        "head slightly down, eyes up to the viewer, hands typing on a laptop",
        "head slightly tilted, eyes to the viewer, one hand touching the beard",
        "head and eyes up towards the title, holding a coffee mug",
        "head and eyes towards the supporting graphic, one hand pointing at it",
    ]

    /// The picture scaled and cropped about its centre to 1080x1920, at the origin.
    private static func cover(_ data: Data) throws -> CIImage {
        guard let image = CIImage(data: data), !image.extent.isEmpty else {
            throw BoreshError("Codex did not return a picture.")
        }
        let size = VerticalExport.size
        let scale = max(size.width / image.extent.width, size.height / image.extent.height)
        let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
        let crop = CGRect(x: scaled.extent.midX - size.width / 2, y: scaled.extent.midY - size.height / 2,
                          width: size.width, height: size.height)
        return scaled.cropped(to: crop).transformed(by: .init(translationX: -crop.minX, y: -crop.minY))
    }

    /// Stores a new thumbnail and returns its file name.
    static func store(_ data: Data, in folder: URL) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A new name each time, so views notice the picture changed.
        let name = "\(UUID().uuidString).jpg"
        try data.write(to: folder.appending(path: name), options: .atomic)
        return name
    }

    /// Removes pictures no clip of the project uses any more.
    static func prune(_ folder: URL, keeping names: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !names.contains(file) {
            try? FileManager.default.removeItem(at: folder.appending(path: file))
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
