import AVKit
import SwiftUI

struct ContentView: View {
    @State private var model = AppModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Choose Video…") { model.chooseVideo() }
                Text(model.videoURL?.lastPathComponent ?? "No video").foregroundStyle(.secondary)
                Button("Choose Transcript…") { model.chooseTranscript() }
                Text(model.transcriptURL?.lastPathComponent ?? "No transcript").foregroundStyle(.secondary)
                Spacer()
                Button("Find Clips") { Task { await model.findClips() } }
                    .disabled(model.videoURL == nil || model.transcriptURL == nil || model.busy)
            }
            .disabled(model.busy)
            HSplitView {
                List(model.clips, selection: $model.selection) { clip in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(clip.title).font(.headline)
                        Text("\(time(clip.start)) – \(time(clip.end))  (\(Int(clip.end - clip.start)) s)")
                            .monospacedDigit()
                        Text(clip.reason).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .frame(minWidth: 260)
                PlayerView(player: model.player)
                    .frame(minWidth: 420, minHeight: 300)
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.status).textSelection(.enabled).lineLimit(6)
                Spacer()
                Button("Preview") { model.preview() }
                    .disabled(model.selectedClip == nil)
                Button("Export Short…") { Task { await model.export() } }
                    .disabled(model.selectedClip == nil || model.busy)
            }
        }
        .padding()
        .frame(minWidth: 820, minHeight: 520)
    }

    private func time(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}

/// AppKit's player view, with the standard playback controls.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
}
