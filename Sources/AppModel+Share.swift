import AppKit
import UniformTypeIdentifiers

/// The short being scheduled, as the sheet shows it.
struct ShareDraft {
    let clip: Clip
    var post: YouTubeShare.Post
    var preview: NSImage?
    var error: String?
}

extension AppModel {
    private static let timeKey = "youtubePublishMinutes"
    static let channelKey = "youtubeChannel"

    static func savedChannel() -> YouTubeShare.Channel? {
        UserDefaults.standard.data(forKey: channelKey)
            .flatMap { try? JSONDecoder().decode(YouTubeShare.Channel.self, from: $0) }
    }

    /// Opens the scheduling sheet for the selected clip.
    func shareToYouTube() {
        guard !busy, let videoURL, let clip = selectedClip else { return }
        player.pause()
        let minutes = UserDefaults.standard.object(forKey: Self.timeKey) as? Int ?? 11 * 60
        share = ShareDraft(clip: clip, post: YouTubeShare.Post(
            title: clip.title, description: clip.postDescription ?? "",
            publishAt: YouTubeShare.defaultPublish(minutes: minutes)))
        hasYouTubeClient = YouTubeShare.Client.load() != nil
        if let name = clip.thumbnail, let picture = NSImage(contentsOf: thumbnailURL(name)) {
            share?.preview = picture
            return
        }
        Task {
            guard let frame = try? await Thumbnail.frame(of: videoURL, at: (clip.start + clip.end) / 2),
                  share?.clip.id == clip.id else { return }
            share?.preview = NSImage(data: frame)
        }
    }

    func closeShare() {
        signInTask?.cancel()
        share = nil
    }

    func chooseYouTubeClient() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose the client file downloaded from Google Cloud."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try YouTubeShare.Client.install(url)
            hasYouTubeClient = true
            share?.error = nil
        } catch {
            share?.error = error.localizedDescription
        }
    }

    func connectYouTube() {
        guard signInTask == nil, let client = YouTubeShare.Client.load() else { return }
        share?.error = nil
        signInTask = Task {
            defer { signInTask = nil }
            do {
                let found = try await YouTubeShare.signIn(client) { NSWorkspace.shared.open($0) }
                try Task.checkCancellation()
                try YouTubeShare.Keychain.write(found.refresh)
                UserDefaults.standard.set(try? JSONEncoder().encode(found.channel), forKey: Self.channelKey)
                channel = found.channel
                NSApp.activate()
            } catch {
                if !Task.isCancelled { share?.error = error.localizedDescription }
            }
        }
    }

    func disconnectYouTube() {
        let token = YouTubeShare.Keychain.read()
        forgetYouTube()
        if let token { Task { await YouTubeShare.revoke(token) } }
    }

    private func forgetYouTube() {
        YouTubeShare.Keychain.delete()
        UserDefaults.standard.removeObject(forKey: Self.channelKey)
        channel = nil
    }

    /// Asks YouTube whether the shorts that are due have gone public. Quiet on
    /// failure: they stay marked scheduled and are asked about again.
    // ponytail: a published mark is never rechecked, so a video deleted later keeps it.
    func checkPublished() async {
        let due = clips.compactMap(\.upload).filter { !$0.published && $0.publishAt <= .now }.map(\.video)
        guard !due.isEmpty, let client = YouTubeShare.Client.load(), let refresh = YouTubeShare.Keychain.read(),
              let access = try? await YouTubeShare.accessToken(client, refresh: refresh),
              let found = try? await YouTubeShare.publicVideos(Array(due.prefix(50)), access: access)
        else { return }
        // By video, as another project may be open by now.
        for i in clips.indices where found.contains(clips[i].upload?.video ?? "") {
            clips[i].upload?.published = true
        }
    }

    /// Exports the clip, and uploads it with its thumbnail, scheduled.
    func scheduleUpload() async {
        guard !busy, let draft = share else { return }
        if let problem = YouTubeShare.problem(with: draft.post) {
            share?.error = problem
            return
        }
        share?.error = nil
        busy = true
        exported = nil
        let file = URL.temporaryDirectory.appending(path: "boresh-share-\(UUID().uuidString).mp4")
        defer {
            busy = false
            exportProgress = nil
            try? FileManager.default.removeItem(at: file)
        }
        do {
            // Before the export, so a dead sign-in is reported at once.
            guard let client = YouTubeShare.Client.load(), let refresh = YouTubeShare.Keychain.read() else {
                throw YouTubeShare.Expired()
            }
            let access = try await YouTubeShare.accessToken(client, refresh: refresh)
            startProgress("Exporting Short")
            status = "Exporting."
            try await render(draft.clip, to: file)
            startProgress("Uploading to YouTube")
            status = "Uploading to YouTube."
            let id = try await YouTubeShare.upload(file, post: draft.post, access: access) { [weak self] done in
                Task { @MainActor in
                    if self?.exportProgress != nil { self?.exportProgress = done }
                }
            }
            let time = Calendar.current.dateComponents([.hour, .minute], from: draft.post.publishAt)
            UserDefaults.standard.set((time.hour ?? 11) * 60 + (time.minute ?? 0), forKey: Self.timeKey)
            // Marked before the wait below, so quitting during it does not lose the mark.
            if let i = clips.firstIndex(where: { $0.id == draft.clip.id }) {
                clips[i].upload = Clip.Upload(video: id, publishAt: draft.post.publishAt)
            }
            // The video is on YouTube now, so a refused thumbnail must not read as a
            // failed share: trying again would upload it twice.
            var warning: String?
            if let name = draft.clip.thumbnail {
                do {
                    startProgress("Waiting for YouTube to process")
                    status = "Waiting for YouTube to process, then sending the thumbnail."
                    if try await !YouTubeShare.waitUntilProcessed(id, access: access) {
                        warning = "YouTube is still processing, so check the thumbnail in Studio."
                    }
                    try await YouTubeShare.setThumbnail(thumbnailURL(name), video: id, access: access)
                } catch {
                    warning = "The thumbnail was not set. \(error.localizedDescription)"
                }
            } else {
                warning = "No thumbnail was sent: this clip has none."
            }
            share = nil
            scheduled = Scheduled(video: id, publishAt: draft.post.publishAt, warning: warning)
            status = warning ?? "Scheduled on YouTube."
        } catch {
            if error is YouTubeShare.Expired { forgetYouTube() }
            share?.error = error.localizedDescription
            status = "Sharing failed: \(error.localizedDescription)"
        }
    }
}
