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

    struct Info: Decodable {
        struct Track: Decodable {}
        let id, title: String
        let language: String?
        let subtitles: [String: [Track]]?
        let automaticCaptions: [String: [Track]]?

        enum CodingKeys: String, CodingKey {
            case id, title, language, subtitles
            case automaticCaptions = "automatic_captions"
        }
    }

    /// The caption track in the spoken language: the creator's own if there is one,
    /// else YouTube's automatic one. Translations are never picked.
    static func captionTrack(_ info: Info) -> (language: String, automatic: Bool)? {
        func base(_ code: String) -> String { String(code.prefix { $0 != "-" }) }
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

    /// Saves the video and its transcript in `folder`. Files already there are kept.
    static func download(_ url: URL, to folder: URL, progress: @escaping Progress) async throws -> Result {
        let work = FileManager.default.temporaryDirectory.appending(path: "boresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        progress("Reading the link…", nil)
        let infoFile = work.appending(path: "video.info.json")
        try await run(["--skip-download", "--write-info-json", "-o", "video", "--", url.absoluteString], in: work)
        let info = try JSONDecoder().decode(Info.self, from: Data(contentsOf: infoFile))

        let name = fileName(title: info.title, id: info.id)
        let video = folder.appending(path: "\(name).mp4")
        if !FileManager.default.fileExists(atPath: video.path) {
            do {
                try await fetchVideo(["--load-info-json", infoFile.path], to: video, in: work, progress: progress)
            } catch where error.localizedDescription.contains("HTTP Error 403") {
                // YouTube sometimes refuses a media link. Reading the video again gets new ones.
                progress("YouTube refused the download, trying again…", nil)
                try await fetchVideo(["--", url.absoluteString], to: video, in: work, progress: progress)
            }
        }

        let transcriptFile = folder.appending(path: "\(name).txt")
        if FileManager.default.fileExists(atPath: transcriptFile.path) {
            return Result(video: video, transcript: transcriptFile)
        }
        guard let track = captionTrack(info) else { return Result(video: video, transcript: nil) }
        progress("Downloading captions…", nil)
        do {
            try await run(["--load-info-json", infoFile.path, "--skip-download",
                           track.automatic ? "--write-auto-subs" : "--write-subs",
                           "--sub-langs", track.language, "--sub-format", "json3", "-o", "captions"], in: work)
            let json = work.appending(path: "captions.\(track.language).json3")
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

    /// H.264 and AAC, because AVFoundation cannot read WebM. YouTube keeps them in
    /// separate files above 360p; they are joined here, so ffmpeg is not needed.
    private static func fetchVideo(_ source: [String], to destination: URL, in work: URL,
                                   progress: @escaping Progress) async throws {
        let list = work.appending(path: "files.txt")
        try await run([
            "-f", "(bv[vcodec^=avc1][height<=1080],ba[ext=m4a])/b[ext=mp4]",
            "-o", "stream.%(format_id)s.%(ext)s",
            "--print-to-file", "after_move:filepath", list.path,
            "--newline", "--progress",
            "--progress-template", "download:boresh %(info.vcodec)s %(progress._percent_str)s",
        ] + source, in: work) { line in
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
