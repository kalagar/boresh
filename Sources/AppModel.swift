import AVFoundation
import AppKit
import CoreImage
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class AppModel {
    var videoURL: URL? { didSet { save() } }
    var transcriptURL: URL? { didSet { save() } }
    var clips: [Clip] = [] { didSet { save() } }
    var selection: Clip.ID?
    var status = ""
    var busy = false
    /// The clip whose thumbnail Codex is drawing, and since when.
    var thumbnailInProgress: (clip: Clip.ID, started: Date)?
    var youtubeLink = ""
    var download = Download.idle
    private var downloadTask: Task<Void, Never>?

    /// Where a YouTube link stands, as the start screen shows it.
    enum Download: Equatable {
        case idle
        case running(String, Double?)
        case noCaptions
        case failed(String)

        var running: Bool { if case .running = self { true } else { false } }
    }
    /// 0...1 while a short is being written, nil otherwise.
    var exportProgress: Double?
    var exportStarted = Date.now
    /// The short just saved, until its card is closed.
    var exported: URL?
    var duration = 0.0
    var cues: [Cue] = []
    var captionStyle = CaptionStyle(rawValue: UserDefaults.standard.string(forKey: "captionStyle") ?? "") ?? .box {
        didSet { UserDefaults.standard.set(captionStyle.rawValue, forKey: "captionStyle") }
    }
    var captionFamily = UserDefaults.standard.string(forKey: "captionFamily") ?? Captions.defaultFamily {
        didSet { UserDefaults.standard.set(captionFamily, forKey: "captionFamily") }
    }
    var videoAspect: CGFloat = 16.0 / 9
    var currentTime = 0.0
    var isPlaying = false
    let player = AVPlayer()

    var selectedClip: Clip? { clips.first { $0.id == selection } }

    /// Zoom of the selected clip; each clip keeps its own.
    var zoom: Double {
        get { selectedClip?.zoom ?? 0 }
        set {
            guard let i = clips.firstIndex(where: { $0.id == selection }) else { return }
            clips[i].zoom = newValue
        }
    }

    var pan: Double {
        get { selectedClip?.pan ?? 0 }
        set {
            guard let i = clips.firstIndex(where: { $0.id == selection }) else { return }
            clips[i].pan = newValue
        }
    }

    /// The transcript line the preview shows at the current time.
    private var currentCue: Cue? {
        guard captionStyle != .off, selectedClip != nil,
              let cue = cues.last(where: { $0.start <= currentTime + 0.05 }),
              currentTime < min(cue.end, cue.start + 7), !cue.text.hasPrefix("-->")
        else { return nil }
        return cue
    }

    /// Moves one caption line of the selected clip; nil puts it back.
    func moveCaption(_ line: Double, to offset: CGSize?) {
        guard let i = clips.firstIndex(where: { $0.id == selection }) else { return }
        clips[i].captionOffsets = (clips[i].captionOffsets ?? [:]).merging([line: offset ?? .zero]) { $1 }
        if offset == nil { clips[i].captionOffsets?[line] = nil }
    }

    /// The current caption as a whole frame for the preview, the part of the frame
    /// it takes, and which line it is and how far that line was moved.
    var currentCaption: (picture: CGImage, area: CGRect, line: Double, offset: CGSize)? {
        guard let cue = currentCue else { return nil }
        let offset = selectedClip?.captionOffsets?[cue.start] ?? .zero
        guard let image = Captions.image(cue.text, style: captionStyle, family: captionFamily, offset: offset)
        else { return nil }
        let frame = CGRect(origin: .zero, size: VerticalExport.size)
        guard let picture = CIContext.captions.createCGImage(
            image.composited(over: CIImage(color: .clear).cropped(to: frame)), from: frame) else { return nil }
        return (picture, image.extent, cue.start, offset)
    }

    /// The pan in use at this moment: the face's when following, else the slider's.
    var shownPan: Double {
        selectedClip?.face?.pan(at: currentTime, zoom: zoom, videoAspect: videoAspect,
                                canvas: VerticalExport.size) ?? pan
    }

    var following: Bool { selectedClip?.face != nil }

    func setFollowing(_ on: Bool) async {
        guard let clip = selectedClip else { return }
        guard on else {
            if let i = clips.firstIndex(where: { $0.id == clip.id }) { clips[i].face = nil }
            return
        }
        busy = true
        defer { busy = false }
        await follow(clip)
    }

    private func follow(_ clip: Clip) async {
        guard let videoURL else { return }
        status = "Finding your face."
        do {
            guard let track = try await FaceTrack.find(in: videoURL, from: clip.start, to: clip.end) else {
                status = "No face found in this clip."
                return
            }
            guard let i = clips.firstIndex(where: { $0.id == clip.id }) else { return }
            clips[i].face = track
            // Following needs something cut off at the sides to move into.
            if clips[i].zoom == 0 { clips[i].zoom = 1 }
            status = "Following your face."
        } catch {
            status = "Face tracking failed: \(error.localizedDescription)"
        }
    }

    /// Takes files dropped on the start screen, telling them apart by type.
    func drop(_ urls: [URL]) -> Bool {
        var taken = false
        for url in urls {
            let type = UTType(filenameExtension: url.pathExtension)
            if type?.conforms(to: .movie) == true {
                load(video: url)
                taken = true
            } else if ["txt", "srt", "vtt"].contains(url.pathExtension.lowercased()) {
                load(transcript: url)
                taken = true
            }
        }
        return taken
    }

    // MARK: Saved work

    private struct Saved: Codable {
        let video, transcript: URL?
        let clips: [Clip]
    }

    /// Sample-data runs must never overwrite the real work.
    private var remembers: Bool { ProcessInfo.processInfo.environment["BORESH_DEMO"] == nil }
    private var restoring = false

    private func save() {
        guard remembers, !restoring else { return }
        let saved = Saved(video: videoURL, transcript: transcriptURL, clips: clips)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "work")
    }

    private func restore() {
        guard remembers, let data = UserDefaults.standard.data(forKey: "work"),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              let video = saved.video, FileManager.default.fileExists(atPath: video.path) else { return }
        restoring = true
        defer { restoring = false }
        load(video: video)
        transcriptURL = saved.transcript
        clips = saved.clips
        if let url = saved.transcript, let text = try? String(contentsOf: url, encoding: .utf8) {
            Task {
                let length = try? await AVURLAsset(url: video).load(.duration).seconds
                cues = Transcript.parse(text, duration: length ?? 0)
            }
        }
        if let first = clips.first {
            select(first)
            status = "\(clips.count) clip\(clips.count == 1 ? "" : "s") from last time"
        }
    }

    /// What the scrubber spans: the clip plus a quarter of its length each side.
    var scrubRange: ClosedRange<Double> {
        guard let clip = selectedClip else { return 0...max(duration, 0) }
        let margin = (clip.end - clip.start) / 4
        return max(clip.start - margin, 0)...min(clip.end + margin, max(duration, clip.end))
    }

    init() {
        // The app owns one model for its whole life, so the observer is never removed.
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        _ = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.currentTime = time.seconds
                self.isPlaying = self.player.rate != 0
            }
        }
        restore()
        #if DEBUG
        loadDemo()
        #endif
    }

    func chooseVideo() {
        guard let url = open([.movie]) else { return }
        load(video: url)
    }

    func startDownload() {
        guard !busy else { return }
        guard let url = YouTube.link(youtubeLink) else {
            download = .failed("That is not a YouTube video link.")
            return
        }
        busy = true
        status = ""
        download = .running("Reading the link…", nil)
        downloadTask = Task {
            await fetch(url)
            busy = false
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    private func fetch(_ url: URL) async {
        let folder = URL.moviesDirectory.appending(path: "Boresh")
        do {
            let result = try await YouTube.download(url, to: folder) { [weak self] step, fraction in
                Task { @MainActor in
                    // A late report must not bring the progress bar back.
                    if self?.download.running == true { self?.download = .running(step, fraction) }
                }
            }
            load(video: result.video)
            // Never leave the transcript of an earlier video beside this one.
            transcriptURL = result.transcript
            if let error = result.captionError {
                download = .failed("The video downloaded, but its captions did not.")
                status = error
            } else {
                download = result.transcript == nil ? .noCaptions : .idle
            }
        } catch is CancellationError {
            download = .idle
        } catch {
            let message = error.localizedDescription
            download = .failed(message.hasPrefix("yt-dlp is not installed") ? message
                               : "Could not download this link.")
            status = message
        }
    }

    private func load(video url: URL) {
        videoURL = url
        clips = []
        selection = nil
        status = ""
        duration = 0
        currentTime = 0
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        Task {
            let loaded = try? await AVURLAsset(url: url).load(.duration).seconds
            if videoURL == url { duration = loaded ?? 0 }
            // The displayed shape, after any rotation recorded in the file.
            guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
                  let (natural, transform) = try? await track.load(.naturalSize, .preferredTransform),
                  videoURL == url else { return }
            let shown = natural.applying(transform)
            if shown.width != 0 && shown.height != 0 { videoAspect = abs(shown.width / shown.height) }
        }
    }

    func chooseTranscript() {
        guard let url = open([.plainText, .text, .data]) else { return }
        load(transcript: url)
    }

    private func load(transcript url: URL) {
        if download == .noCaptions { download = .idle }
        transcriptURL = url
        clips = []
        selection = nil
        status = ""
    }

    func findClips() async {
        guard let videoURL, let transcriptURL else { return }
        busy = true
        defer { busy = false }
        status = "Asking Codex for clips. This can take a minute."
        do {
            let text = try String(contentsOf: transcriptURL, encoding: .utf8)
            let duration = try await AVURLAsset(url: videoURL).load(.duration).seconds
            cues = Transcript.parse(text, duration: duration)
            guard !cues.isEmpty else {
                throw BoreshError("No lines like \"23:32 text\" found in the transcript.")
            }
            let found = try await ClipPicker.pick(transcript: text, duration: duration)
            clips = found
            if let first = found.first { select(first) } else { selection = nil }
            status = found.isEmpty ? "Codex returned no usable clips."
                : "\(found.count) clip\(found.count == 1 ? "" : "s") found"
        } catch {
            status = error.localizedDescription
        }
    }

    /// Replaces the selected clip's title and description, leaving its framing alone.
    func writePostText() async {
        guard let clip = selectedClip else { return }
        let spoken = spoken(in: clip)
        guard !spoken.isEmpty else {
            status = "The transcript has no lines for this clip."
            return
        }
        busy = true
        defer { busy = false }
        status = "Asking Codex for a title and description."
        do {
            let text = try await ClipPicker.write(clipText: spoken)
            guard let i = clips.firstIndex(where: { $0.id == clip.id }) else { return }
            clips[i].title = text.title
            clips[i].postDescription = text.description
            status = "Title and description written."
        } catch {
            status = error.localizedDescription
        }
    }

    private func spoken(in clip: Clip) -> String {
        cues.filter { $0.end > clip.start && $0.start < clip.end }
            .map(\.text).joined(separator: "\n")
    }

    /// Draws a thumbnail for the selected clip from the frame on screen, or
    /// from the middle of the clip when the player is outside it.
    func makeThumbnail() async {
        guard let videoURL, let clip = selectedClip else { return }
        player.pause()
        let time = currentTime > clip.start && currentTime < clip.end ? currentTime : (clip.start + clip.end) / 2
        busy = true
        thumbnailInProgress = (clip.id, .now)
        defer {
            busy = false
            thumbnailInProgress = nil
        }
        status = "Asking Codex for a thumbnail. This can take a few minutes."
        do {
            let frame = try await Thumbnail.frame(of: videoURL, at: time)
            let picture = try await ClipPicker.thumbnail(title: clip.title, clipText: spoken(in: clip), frame: frame)
            guard let i = clips.firstIndex(where: { $0.id == clip.id }) else { return }
            clips[i].thumbnail = try Thumbnail.store(Thumbnail.finish(picture))
            // Sample-data runs know nothing of the real clips' pictures.
            if remembers { Thumbnail.prune(keeping: Set(clips.compactMap(\.thumbnail))) }
            status = "Thumbnail ready."
        } catch {
            status = "Thumbnail failed: \(error.localizedDescription)"
        }
    }

    func downloadThumbnail() {
        guard let videoURL, let clip = selectedClip, let name = clip.thumbnail else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.jpeg]
        let number = (clips.firstIndex(of: clip) ?? 0) + 1
        panel.nameFieldStringValue = "\(videoURL.deletingPathExtension().lastPathComponent)-short-\(number)-thumbnail.jpg"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            try Data(contentsOf: Thumbnail.url(name)).write(to: destination, options: .atomic)
            status = "Saved \(destination.lastPathComponent)."
        } catch {
            status = "Saving failed: \(error.localizedDescription)"
        }
    }

    func select(_ clip: Clip) {
        selection = clip.id
        player.pause()
        player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: clip.end, preferredTimescale: 600)
        seek(to: clip.start)
    }

    /// Plays the selected clip and stops at its end.
    func togglePlay() {
        if player.rate != 0 {
            player.pause()
            return
        }
        if let clip = selectedClip, currentTime >= clip.end - 0.1 { seek(to: clip.start) }
        player.play()
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func export() async {
        guard let videoURL, let clip = selectedClip else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        let number = (clips.firstIndex(of: clip) ?? 0) + 1
        panel.nameFieldStringValue = "\(videoURL.deletingPathExtension().lastPathComponent)-short-\(number).mp4"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        guard destination.standardizedFileURL != videoURL.standardizedFileURL else {
            status = "Choose a different name; that is the source video."
            return
        }
        busy = true
        exported = nil
        exportProgress = 0
        exportStarted = .now
        defer {
            busy = false
            exportProgress = nil
        }
        status = "Exporting."
        do {
            let captions = Captions.make(cues, from: clip.start, to: clip.end,
                                         style: captionStyle, family: captionFamily,
                                         offsets: clip.captionOffsets ?? [:])
            try await VerticalExport.export(source: videoURL, start: clip.start, end: clip.end,
                                            zoom: clip.zoom, pan: clip.pan,
                                            captions: captions, face: clip.face, to: destination) { [weak self] done in
                Task { @MainActor in
                    // A late report must not bring the ring back.
                    if self?.exportProgress != nil { self?.exportProgress = done }
                }
            }
            status = "Saved \(destination.lastPathComponent)."
            exported = destination
        } catch {
            status = "Export failed: \(error.localizedDescription)"
        }
    }

    #if DEBUG
    /// For screenshots: BORESH_DEMO names a folder with video.mp4, transcript.txt and clips.json.
    private func loadDemo() {
        guard let path = ProcessInfo.processInfo.environment["BORESH_DEMO"] else { return }
        let folder = URL(filePath: path)
        load(video: folder.appending(path: "video.mp4"))
        transcriptURL = folder.appending(path: "transcript.txt")
        cues = Transcript.parse((try? String(contentsOf: folder.appending(path: "transcript.txt"), encoding: .utf8)) ?? "",
                                duration: 3600)
        Task {
            let data = (try? Data(contentsOf: folder.appending(path: "clips.json"))) ?? Data()
            clips = (try? ClipPicker.decode(data, duration: 3600)) ?? []
            if let first = clips.first { select(first) }
            status = clips.isEmpty ? "" : "\(clips.count) clips found"
        }
    }
    #endif

    private func open(_ types: [UTType]) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension CIContext {
    static let captions = CIContext()
}
