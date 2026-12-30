import Foundation

/// One video and the work done on it, kept in a `.boresh` folder the user can put
/// anywhere. The video is only pointed to; the transcript and thumbnails are inside.
struct Project {
    static let fileExtension = "boresh"
    /// Where new projects go until the user moves them.
    static let defaultFolder = URL.moviesDirectory.appending(path: "Boresh/Projects")

    var folder: URL
    var video: URL
    var transcript: URL?
    var clips: [Clip] = []
    var captionStyle: CaptionStyle?
    var captionFamily: String?
    /// The sound track chosen, when the video has several.
    var audioTrack: Int32?

    var name: String { folder.deletingPathExtension().lastPathComponent }
    var thumbnails: URL { folder.appending(path: "thumbnails") }

    private struct File: Codable {
        /// A bookmark finds the video after it is renamed or moved; the path covers
        /// a bookmark that no longer resolves.
        var videoBookmark: Data?
        var videoPath: String
        /// File name inside the project folder.
        var transcript: String?
        var clips: [Clip]
        var captionStyle, captionFamily: String?
        var audioTrack: Int32?
    }

    private static func manifest(_ folder: URL) -> URL { folder.appending(path: "project.json") }

    /// A project folder for a new video, not yet taken by another project.
    static func freeFolder(for video: URL, in parent: URL = defaultFolder) -> URL {
        // Without the video id a YouTube download adds.
        let name = video.deletingPathExtension().lastPathComponent
            .replacing(/\s\[[A-Za-z0-9_-]{11}\]/, with: "")
        var folder = parent.appending(path: "\(name).\(fileExtension)")
        var number = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = parent.appending(path: "\(name) \(number).\(fileExtension)")
            number += 1
        }
        return folder
    }

    /// The video may be missing; the caller has to check.
    static func read(_ folder: URL) throws -> Project {
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: manifest(folder)))
        var stale = false
        let found = file.videoBookmark.flatMap { try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &stale) }
        // A project can come from anyone: names must not lead outside its folder,
        // and a clip must end after it starts.
        func inside(_ name: String) -> String { URL(filePath: name).lastPathComponent }
        let clips = file.clips.filter { $0.start >= 0 && $0.start < $0.end }.map { clip in
            var clip = clip
            clip.thumbnail = clip.thumbnail.map(inside)
            return clip
        }
        return Project(folder: folder, video: found ?? URL(filePath: file.videoPath),
                       transcript: file.transcript.map { folder.appending(path: inside($0)) },
                       clips: clips,
                       captionStyle: file.captionStyle.flatMap(CaptionStyle.init),
                       captionFamily: file.captionFamily, audioTrack: file.audioTrack)
    }

    /// Writes the project, copying the transcript in when it comes from elsewhere.
    mutating func write() throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if let source = transcript {
            var name = source.lastPathComponent
            if name == "project.json" || name == "thumbnails" { name = "transcript.txt" }
            let copy = folder.appending(path: name)
            if source.standardizedFileURL.path != copy.standardizedFileURL.path,
               let data = try? Data(contentsOf: source) {
                try data.write(to: copy, options: .atomic)
                transcript = copy
            }
        }
        let inside = transcript.flatMap {
            $0.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
                ? $0.lastPathComponent : nil
        }
        let file = File(videoBookmark: try? video.bookmarkData(), videoPath: video.path,
                        transcript: inside, clips: clips,
                        captionStyle: captionStyle?.rawValue, captionFamily: captionFamily,
                        audioTrack: audioTrack)
        try JSONEncoder().encode(file).write(to: Self.manifest(folder), options: .atomic)
    }

    /// Moves the whole project, replacing whatever is at `destination`.
    mutating func move(to destination: URL) throws {
        guard destination.standardizedFileURL.path != folder.standardizedFileURL.path else { return }
        let files = FileManager.default
        if files.fileExists(atPath: destination.path) {
            // Only another project may be replaced.
            guard files.fileExists(atPath: Self.manifest(destination).path) else {
                throw BoreshError("\(destination.lastPathComponent) exists and is not a Boresh project.")
            }
            try files.trashItem(at: destination, resultingItemURL: nil)
        }
        try files.moveItem(at: folder, to: destination)
        if let transcript { self.transcript = destination.appending(path: transcript.lastPathComponent) }
        folder = destination
    }
}

/// The projects opened lately, newest first, remembered as bookmarks so that
/// projects moved in Finder are still found.
enum RecentProjects {
    private static let key = "recentProjects"
    private static let datesKey = "projectsOpened"

    static func list(_ defaults: UserDefaults = .standard) -> [URL] {
        (defaults.array(forKey: key) as? [Data] ?? []).compactMap { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
                  // A project dragged to the Trash is gone as far as the list goes.
                  !url.pathComponents.contains(".Trash"),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        }
    }

    static func add(_ folder: URL, _ defaults: UserDefaults = .standard) {
        let others = list(defaults).filter { $0.standardizedFileURL.path != folder.standardizedFileURL.path }
        defaults.set(([folder] + others).compactMap { try? $0.bookmarkData() }, forKey: key)
        var dates = defaults.dictionary(forKey: datesKey) ?? [:]
        dates[folder.standardizedFileURL.path] = Date.now
        defaults.set(dates, forKey: datesKey)
    }

    static func opened(_ folder: URL, _ defaults: UserDefaults = .standard) -> Date? {
        defaults.dictionary(forKey: datesKey)?[folder.standardizedFileURL.path] as? Date
    }

    /// Forgets the project; its files stay where they are.
    static func remove(_ folder: URL, _ defaults: UserDefaults = .standard) {
        let others = list(defaults).filter { $0.standardizedFileURL.path != folder.standardizedFileURL.path }
        defaults.set(others.compactMap { try? $0.bookmarkData() }, forKey: key)
    }
}
