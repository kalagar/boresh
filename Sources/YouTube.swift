import AVFoundation
import os

/// Downloads a YouTube video and its captions with the `yt-dlp` command-line tool.
enum YouTube {
    struct Result {
        let video: URL
        /// Nil when the video has no captions in its own language, or they failed to download.
        let transcript: URL?
        /// Why the captions failed, when the video has them.
        var captionError: String?
    }

    /// What is being done, and how far along it is when that is known.
    typealias Progress = @Sendable (String, Double?) -> Void

    /// The link if it points at YouTube, so nothing else is handed to the tool.
    static func link(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host()?.lowercased(), url.path().count > 1,
              ["youtube.com", "youtu.be"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        return url
    }

    /// Where a downloaded video came from, read from the id `fileName` puts in its
    /// name. Nil for other files, and for a download that was renamed.
    static func source(of video: URL) -> String? {
        let name = video.deletingPathExtension().lastPathComponent
        // A dub has its language after the id.
        guard let match = name.firstMatch(of: /\s\[([A-Za-z0-9_-]{11})\](\.[A-Za-z0-9-]+)?$/) else { return nil }
        return "https://youtu.be/\(match.1)"
    }

    struct Info: Decodable, Equatable, Sendable {
        struct Track: Decodable, Equatable {}
        struct Format: Decodable, Equatable {
            let acodec, vcodec, ext, language: String?
            let languagePreference: Int?

            enum CodingKeys: String, CodingKey {
                case acodec, vcodec, ext, language
                case languagePreference = "language_preference"
            }
        }
        let id, title: String
        let language: String?
        let subtitles: [String: [Track]]?
        let automaticCaptions: [String: [Track]]?
        var formats: [Format]?

        enum CodingKeys: String, CodingKey {
            case id, title, language, subtitles, formats
            case automaticCaptions = "automatic_captions"
        }
    }

    /// A sound track on offer: the original or a dub.
    struct Audio: Hashable, Sendable {
        let code: String
        let original: Bool
        var name: String { (Language.name(code) ?? code) + (original ? " (original)" : "") }
    }

    /// A caption track on offer.
    struct Subtitle: Hashable, Sendable {
        let code: String
        let automatic, translated: Bool
        var name: String {
            let language = Language.name(code.replacingOccurrences(of: "-orig", with: "")) ?? code
            return language + (translated ? " (auto-translated)" : automatic ? " (automatic)" : "")
        }
    }

    /// What a link offers, kept until the user has chosen.
    struct Listing: Equatable, Sendable {
        let info: Info
        /// What `yt-dlp` said, handed back to it for the download.
        let data: Data
        var audios: [Audio] { YouTube.audios(info) }
        var subtitles: [Subtitle] { YouTube.subtitles(info) }
        var hasChoice: Bool { audios.count > 1 || subtitles.count > 1 }
        /// Persian when there is a Persian dub, else the original.
        var defaultAudio: Audio? { audios.first { Language.isPersian($0.code) } ?? audios.first { $0.original } }
        func defaultSubtitle(for audio: Audio?) -> Subtitle? { YouTube.defaultSubtitle(info, audio: audio) }
    }

    /// Language codes go into `yt-dlp` options, so only plain ones are used.
    private static func plain(_ code: String) -> Bool { code.wholeMatch(of: /[A-Za-z0-9-]{1,20}/) != nil }

    private static func base(_ code: String) -> String { String(code.prefix { $0 != "-" }) }

    /// Empty unless there is more than one language to choose from.
    static func audios(_ info: Info) -> [Audio] {
        var original: [String: Bool] = [:]
        for format in info.formats ?? [] {
            guard format.vcodec == "none", format.acodec != "none", format.ext == "m4a",
                  let code = format.language, plain(code) else { continue }
            original[code] = original[code] == true || (format.languagePreference ?? 0) > 0
        }
        guard original.count > 1 else { return [] }
        return original.map { Audio(code: $0.key, original: $0.value) }.sorted { $0.name < $1.name }
    }

    /// The creator's own tracks, the automatic one of the speech, and YouTube's
    /// translations into Persian and the dubbed languages.
    static func subtitles(_ info: Info) -> [Subtitle] {
        let manual = (info.subtitles ?? [:]).keys.filter { $0 != "live_chat" && plain($0) }
        let automatic = Set((info.automaticCaptions ?? [:]).keys.filter(plain))
        let original = automatic.sorted().first { $0.hasSuffix("-orig") }
        let spoken = original.map { String($0.dropLast(5)) } ?? info.language
        var list = manual.map { Subtitle(code: $0, automatic: false, translated: false) }
        var covered = Set(manual.map(base))
        if let original {
            list.append(Subtitle(code: original, automatic: true, translated: false))
            covered.insert(base(original))
        }
        for code in ["fa"] + audios(info).map(\.code) where !covered.contains(base(code)) {
            guard let found = automatic.contains(code) ? code
                    : automatic.contains(base(code)) ? base(code) : nil else { continue }
            list.append(Subtitle(code: found, automatic: true,
                                 translated: spoken.map { base($0) != base(found) } ?? false))
            covered.insert(base(found))
        }
        return list.sorted { $0.name < $1.name }
    }

    /// Persian text when the video has it, else text matching the chosen sound.
    static func defaultSubtitle(_ info: Info, audio: Audio?) -> Subtitle? {
        let list = subtitles(info)
        func first(_ language: String, where matches: (Subtitle) -> Bool = { _ in true }) -> Subtitle? {
            list.first { base($0.code) == base(language) && matches($0) }
        }
        // A translation is only the first choice when the sound is Persian too.
        if let persian = first("fa", where: { !$0.translated }) { return persian }
        if let audio, Language.isPersian(audio.code), let persian = first("fa") { return persian }
        if let audio, !audio.original, let matching = first(audio.code) { return matching }
        guard let track = captionTrack(info) else { return nil }
        return list.first { $0.code == track.language }
    }

    /// The caption track in the spoken language: the creator's own if there is one,
    /// else YouTube's automatic one. Translations are never picked.
    static func captionTrack(_ info: Info) -> (language: String, automatic: Bool)? {
        let manual = (info.subtitles ?? [:]).keys.filter { $0 != "live_chat" }.sorted()
        let automatic = (info.automaticCaptions ?? [:]).keys.sorted()
        // YouTube marks the track transcribed from the audio itself with "-orig".
        let original = automatic.first { $0.hasSuffix("-orig") }
        let spoken = info.language ?? original.map { String($0.dropLast(5)) }

        if let spoken {
            if let own = manual.first(where: { $0 == spoken })
                ?? manual.first(where: { base($0) == base(spoken) }) {
                return (own, false)
            }
        } else if let own = manual.first(where: { base($0) == "en" }) ?? manual.first {
            // YouTube did not say what is spoken, so English is the best guess.
            return (own, false)
        }
        if let original { return (original, true) }
        if let spoken, automatic.contains(spoken) { return (spoken, true) }
        return nil
    }

    /// Turns YouTube's `json3` captions into the `mm:ss text` lines Boresh reads.
    static func transcript(json3 data: Data) throws -> String {
        struct File: Decodable {
            struct Event: Decodable {
                struct Segment: Decodable { let utf8: String? }
                let tStartMs: Int?
                let segs: [Segment]?
            }
            let events: [Event]
        }
        var lines: [(second: Int, text: String)] = []
        for event in try JSONDecoder().decode(File.self, from: data).events {
            let text = (event.segs ?? []).compactMap(\.utf8).joined()
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty, let start = event.tStartMs else { continue }
            let second = start / 1000
            // Two lines in one second would leave the first with no time on screen.
            if lines.last?.second == second {
                lines[lines.count - 1].text += " " + text
            } else {
                lines.append((second, text))
            }
        }
        return lines.map { line in
            let (hours, minutes, seconds) = (line.second / 3600, line.second / 60 % 60, line.second % 60)
            let stamp = hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
                : String(format: "%02d:%02d", minutes, seconds)
            return "\(stamp) \(line.text)"
        }.joined(separator: "\n")
    }

    /// A file name from the title, short enough for any script and unique by video.
    static func fileName(title: String, id: String) -> String {
        var name = title.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters))
            .joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        while name.utf8.count > 150 { name.removeLast() }
        return name.isEmpty ? id : "\(name) [\(id)]"
    }

    /// Asks what a link offers, without downloading it.
    static func read(_ url: URL) async throws -> Listing {
        let work = try workFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        try await run(["--skip-download", "--write-info-json", "-o", "video", "--", url.absoluteString], in: work)
        let data = try Data(contentsOf: work.appending(path: "video.info.json"))
        return Listing(info: try JSONDecoder().decode(Info.self, from: data), data: data)
    }

    private static func workFolder() throws -> URL {
        let work = FileManager.default.temporaryDirectory.appending(path: "boresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        return work
    }

    /// Saves the video with the chosen sound, and the chosen captions as its
    /// transcript, in `folder`. Files already there are kept.
    static func download(_ listing: Listing, audio: Audio?, subtitle: Subtitle?, to folder: URL,
                         progress: @escaping Progress) async throws -> Result {
        let work = try workFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let infoFile = work.appending(path: "video.info.json")
        try listing.data.write(to: infoFile)

        let name = fileName(title: listing.info.title, id: listing.info.id)
        // A dub is a file of its own, beside the original.
        let dub = audio.flatMap { $0.original ? nil : $0.code }
        let video = folder.appending(path: dub.map { "\(name).\($0).mp4" } ?? "\(name).mp4")
        if !FileManager.default.fileExists(atPath: video.path) {
            try await fetchVideo(infoFile, dub: dub, to: video, in: work, progress: progress)
        }

        guard let subtitle else { return Result(video: video, transcript: nil) }
        let transcriptFile = folder.appending(path: "\(name).\(subtitle.code).txt")
        if FileManager.default.fileExists(atPath: transcriptFile.path) {
            return Result(video: video, transcript: transcriptFile)
        }
        progress("Downloading captions…", nil)
        do {
            try await run(["--load-info-json", infoFile.path, "--skip-download",
                           subtitle.automatic ? "--write-auto-subs" : "--write-subs",
                           "--sub-langs", subtitle.code, "--sub-format", "json3", "-o", "captions"], in: work)
            let json = work.appending(path: "captions.\(subtitle.code).json3")
            let text = try transcript(json3: Data(contentsOf: json))
            guard !text.isEmpty else { return Result(video: video, transcript: nil) }
            try text.write(to: transcriptFile, atomically: true, encoding: .utf8)
        } catch {
            try Task.checkCancellation()
            // The video is already here, so it is still worth handing over.
            return Result(video: video, transcript: nil, captionError: error.localizedDescription)
        }
        return Result(video: video, transcript: transcriptFile)
    }

    /// The largest picture AVFoundation can read: H.264 or 8-bit VP9 in MP4, the only
    /// way to get above 1080p. Not WebM, and not AV1, which needs an M3 Mac. YouTube
    /// keeps picture and AAC sound in separate files; they are joined here.
    private static func fetchVideo(_ info: URL, dub: String?, to destination: URL, in work: URL,
                                   progress: @escaping Progress) async throws {
        let list = work.appending(path: "files.txt")
        let picture = #"bv[ext=mp4][vcodec~='^(avc1|vp0?9(\.00|$))']"#
        // A dub has no fallback: the ready-made file only has the original sound.
        let format = dub.map { "(\(picture),ba[acodec^=mp4a][language=\($0)])" }
            ?? "(\(picture),ba[acodec^=mp4a])/b[ext=mp4]"
        try await run([
            "--load-info-json", info.path,
            "-f", format, "-S", "res,fps,br",
            "-o", "stream.%(format_id)s.%(ext)s",
            "--print-to-file", "after_move:filepath", list.path,
            "--newline", "--progress",
            "--progress-template", "download:boresh %(info.vcodec)s %(progress._percent_str)s",
        ], in: work) { line in
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[0] == "boresh",
                  let percent = Double(parts[2].dropLast()) else { return }
            progress(parts[1] == "none" ? "Downloading audio…" : "Downloading video…", percent / 100)
        }

        let files = try String(contentsOf: list, encoding: .utf8)
            .split(whereSeparator: \.isNewline).map { URL(filePath: String($0)) }
        progress("Putting video and audio together…", nil)
        let joined = work.appending(path: "joined.mp4")
        try await join(files, to: joined)
        if dub != nil, try await AVURLAsset(url: joined).loadTracks(withMediaType: .audio).isEmpty {
            throw BoreshError("The chosen audio could not be downloaded.")
        }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: joined, to: destination)
    }

    /// Copies the first video and the first audio track of `files` into one MP4.
    static func join(_ files: [URL], to output: URL) async throws {
        let composition = AVMutableComposition()
        for type in [AVMediaType.video, .audio] {
            for file in files {
                let asset = AVURLAsset(url: file)
                guard let source = try await asset.loadTracks(withMediaType: type).first else { continue }
                let track = composition.addMutableTrack(withMediaType: type,
                                                        preferredTrackID: kCMPersistentTrackID_Invalid)
                let declared = try await source.load(.timeRange)
                let real = CMTimeRange(start: declared.start,
                                       end: min(declared.end, try lastSampleEnd(of: source, in: asset)))
                try track?.insertTimeRange(real, of: source, at: .zero)
                if type == .video { track?.preferredTransform = try await source.load(.preferredTransform) }
                break
            }
        }
        guard !composition.tracks(withMediaType: .video).isEmpty,
              let session = AVAssetExportSession(asset: composition,
                                                 presetName: AVAssetExportPresetPassthrough)
        else { throw BoreshError("The downloaded file has no video that Boresh can read.") }
        try await session.export(to: output, as: .mp4)
    }

    /// Where the media really stops. AVFoundation reports YouTube's fragmented
    /// streams as twice their length, so the declared duration cannot be used.
    private static func lastSampleEnd(of track: AVAssetTrack, in asset: AVAsset) throws -> CMTime {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? BoreshError("The download cannot be read.") }
        var end = CMTime.zero
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            // Empty marker buffers carry the wrong, declared end.
            guard buffer.numSamples > 0, buffer.presentationTimeStamp.isNumeric else { continue }
            end = max(end, buffer.presentationTimeStamp + buffer.duration)
        }
        if let error = reader.error { throw error }
        return end
    }

    /// Runs `yt-dlp`, passing on each line it prints. Cancelling the task stops it.
    private static func run(_ arguments: [String], in directory: URL,
                            line report: (String) -> Void = { _ in }) async throws {
        try Task.checkCancellation()
        let process = Process()
        // A login shell, because apps opened from Finder do not inherit your PATH.
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-lc", #"exec yt-dlp --ignore-config --no-playlist "$@""#, "zsh"] + arguments
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let exit = AsyncStream<Int32>.makeStream()
        process.terminationHandler = {
            exit.continuation.yield($0.terminationStatus)
            exit.continuation.finish()
        }
        try process.run()
        let pid = process.processIdentifier
        let running = OSAllocatedUnfairLock(initialState: true)
        var tail: [String] = []
        let status = await withTaskCancellationHandler {
            var buffer = Data()
            for await chunk in chunks(of: pipe.fileHandleForReading) {
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let text = String(decoding: buffer[..<newline], as: UTF8.self)
                    buffer.removeSubrange(...newline)
                    report(text)
                    if !text.hasPrefix("boresh ") { tail = Array((tail + [text]).suffix(6)) }
                }
            }
            // Its own task, so a cancelled download still waits for the tool to quit.
            let status = await Task.detached {
                for await status in exit.stream { return status }
                return Int32(-1)
            }.value
            running.withLock { $0 = false }
            return status
        } onCancel: {
            running.withLock { if $0 { _ = kill(pid, SIGTERM) } }
        }
        try Task.checkCancellation()
        if status == 127 { throw BoreshError("yt-dlp is not installed. Run: brew install yt-dlp") }
        guard status == 0 else {
            throw BoreshError("yt-dlp failed (exit \(status)).\n" + tail.joined(separator: "\n"))
        }
    }

    /// The pipe's output as it arrives, ending when the writer closes it.
    private static func chunks(of handle: FileHandle) -> AsyncStream<Data> {
        let (stream, continuation) = AsyncStream<Data>.makeStream()
        // A thread of its own, so the pipe keeps draining even after a cancel.
        Thread.detachNewThread {
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                continuation.yield(data)
            }
            continuation.finish()
        }
        return stream
    }
}
