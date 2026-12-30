@preconcurrency import AVFoundation

/// The sound tracks of a video file that has several, such as a dubbed one.
struct AudioTrack: Identifiable, Equatable, Sendable {
    let id: CMPersistentTrackID
    let name: String
    let persian: Bool

    /// Empty when there is nothing to choose between.
    static func list(of video: URL) async -> [AudioTrack] {
        guard let tracks = try? await AVURLAsset(url: video).loadTracks(withMediaType: .audio),
              tracks.count > 1 else { return [] }
        var list: [AudioTrack] = []
        for (number, track) in tracks.enumerated() {
            let code = (try? await track.load(.languageCode)) ?? nil
            let language = code == "und" ? nil : code.flatMap(Language.name)
            list.append(AudioTrack(id: track.trackID, name: language ?? "Track \(number + 1)",
                                   persian: code.map(Language.isPersian) ?? false))
        }
        return list
    }

    /// The video with only the chosen sound track, or the file as it is when none is chosen.
    static func asset(_ video: URL, only id: CMPersistentTrackID?) async throws -> AVAsset {
        let asset = AVURLAsset(url: video)
        guard let id,
              let picture = try await asset.loadTracks(withMediaType: .video).first,
              let sound = try await asset.loadTracks(withMediaType: .audio).first(where: { $0.trackID == id })
        else { return asset }
        let composition = AVMutableComposition()
        for source in [picture, sound] {
            let track = composition.addMutableTrack(withMediaType: source.mediaType,
                                                    preferredTrackID: kCMPersistentTrackID_Invalid)
            let range = try await source.load(.timeRange)
            // Kept at its own time, so clip and caption times still match.
            try track?.insertTimeRange(range, of: source, at: range.start)
            if source.mediaType == .video { track?.preferredTransform = try await source.load(.preferredTransform) }
        }
        return composition
    }
}

enum Language {
    static func isPersian(_ code: String) -> Bool {
        ["fa", "fas", "per"].contains(String(code.prefix { $0 != "-" }))
    }

    static func name(_ code: String) -> String? {
        Locale(identifier: "en_US").localizedString(forIdentifier: code)
    }
}
