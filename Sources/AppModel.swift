import AVFoundation
import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class AppModel {
    var videoURL: URL?
    var transcriptURL: URL?
    var clips: [Clip] = []
    var selection: Clip.ID?
    var status = ""
    var busy = false
    let player = AVPlayer()

    var selectedClip: Clip? { clips.first { $0.id == selection } }

    func chooseVideo() {
        guard let url = open([.movie]) else { return }
        videoURL = url
        clips = []
        selection = nil
        status = ""
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    func chooseTranscript() {
        guard let url = open([.plainText, .text, .data]) else { return }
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
            guard !Transcript.parse(text, duration: duration).isEmpty else {
                throw BoreshError("No lines like \"23:32 text\" found in the transcript.")
            }
            let found = try await ClipPicker.pick(transcript: text, duration: duration)
            clips = found
            selection = found.first?.id
            status = found.isEmpty ? "Codex returned no usable clips." : ""
        } catch {
            status = error.localizedDescription
        }
    }

    /// Plays the selected clip and stops at its end.
    func preview() {
        guard let clip = selectedClip, let item = player.currentItem else { return }
        item.forwardPlaybackEndTime = CMTime(seconds: clip.end, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: clip.start, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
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
        defer { busy = false }
        status = "Exporting."
        do {
            try await VerticalExport.export(source: videoURL, start: clip.start, end: clip.end, to: destination)
            status = "Saved \(destination.lastPathComponent)."
        } catch {
            status = "Export failed: \(error.localizedDescription)"
        }
    }

    private func open(_ types: [UTType]) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        return panel.runModal() == .OK ? panel.url : nil
    }
}
