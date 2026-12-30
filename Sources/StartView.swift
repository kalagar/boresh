import SwiftUI
import UniformTypeIdentifiers

/// The setup card in the middle of the window, shown until there are clips.
/// Design: Stitch "Boresh — Start Screen", with the full logo and gold palette.
struct StartView: View {
    @Bindable var model: AppModel
    /// Set when there are clips to return to.
    var back: (() -> Void)?

    var body: some View {
        VStack(spacing: 24) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 72)
                .accessibilityLabel("Boresh")
            VStack(spacing: 16) {
                linkField
                HStack(spacing: 12) {
                    Rectangle().fill(Theme.outlineVariant).frame(height: 1)
                    Text("or").font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    Rectangle().fill(Theme.outlineVariant).frame(height: 1)
                }
                fileRow("Video", icon: "film", url: model.videoURL,
                        detail: model.duration > 0 ? Duration.seconds(model.duration)
                            .formatted(.time(pattern: .minuteSecond)) : nil) { model.chooseVideo() }
                fileRow("Transcript", icon: "doc.text", url: model.transcriptURL, detail: nil) {
                    model.chooseTranscript()
                }
                Button { Task { await model.findClips() } } label: {
                    Text("Find Clips").frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.videoURL == nil || model.transcriptURL == nil || model.busy)
            }
            .padding(24)
            .box(Theme.container, border: Theme.outlineVariant, radius: 12)
            .dropDestination(for: URL.self) { urls, _ in !model.busy && model.drop(urls) }
            HStack(spacing: 8) {
                // A download shows its own progress under the link.
                if model.busy && !model.download.running { ProgressView().controlSize(.small) }
                Text(model.status)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
            .font(.system(size: 12))
            .frame(minHeight: 32)
            HStack(spacing: 20) {
                if let back {
                    Button("Back to clips", action: back)
                }
                if !model.recentProjects.isEmpty {
                    Button("All projects") { model.showProjects() }
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.accent)
            .disabled(model.busy)
        }
        .frame(width: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }

    private var linkField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("YouTube link")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 12) {
                Image(systemName: "link").foregroundStyle(Theme.textSecondary)
                TextField("YouTube link", text: $model.youtubeLink,
                          prompt: Text("Paste a YouTube video link").foregroundStyle(Theme.textSecondary))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                    .disabled(model.busy)
                    .onSubmit { model.startDownload() }
                if model.download.running {
                    smallButton("Cancel") { model.cancelDownload() }
                } else if case .choosing = model.download {
                    EmptyView()
                } else {
                    smallButton("Download") { model.startDownload() }
                        .disabled(model.busy || model.youtubeLink.isEmpty)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .box(Theme.containerHigh, border: Theme.outlineVariant, radius: 8)
            downloadNote
        }
    }

    @ViewBuilder private var downloadNote: some View {
        switch model.download {
        case .idle:
            EmptyView()
        case let .running(step, fraction):
            if let fraction {
                ProgressView(value: min(max(fraction, 0), 1)).tint(Theme.accent)
                note("\(step) \(fraction.formatted(.percent.precision(.fractionLength(0))))")
            } else {
                ProgressView().progressViewStyle(.linear).tint(Theme.accent)
                note(step)
            }
        case let .choosing(listing):
            choices(listing)
        case .noCaptions:
            note("This video has no captions. Choose a transcript file below.")
        case let .failed(message):
            note(message, .red)
        }
    }

    /// The audio and captions to download, when the video has more than one.
    private func choices(_ listing: YouTube.Listing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !listing.audios.isEmpty {
                Dropdown("Audio", value: model.youtubeAudio?.name ?? "") {
                    Picker("Audio", selection: $model.youtubeAudio) {
                        ForEach(listing.audios, id: \.self) { Text($0.name).tag(Optional($0)) }
                    }
                }
            }
            if !listing.subtitles.isEmpty {
                Dropdown("Transcript", value: model.youtubeSubtitle?.name ?? "None") {
                    Picker("Transcript", selection: $model.youtubeSubtitle) {
                        ForEach(listing.subtitles, id: \.self) { Text($0.name).tag(Optional($0)) }
                    }
                }
            }
            HStack {
                smallButton("Download") { model.confirmDownload() }
                smallButton("Cancel") { model.cancelDownload() }
            }
        }
        .padding(.top, 4)
    }

    private func note(_ text: String, _ colour: Color = Theme.textSecondary) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(colour)
    }

    private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .box(Theme.containerHighest, border: Theme.outlineVariant, radius: 8)
        }
    }

    private func fileRow(_ label: String, icon: String, url: URL?, detail: String?,
                         choose: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(url == nil ? Theme.textSecondary : Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(url == nil ? Theme.containerHigh : Theme.accent.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(url?.lastPathComponent ?? "Drop a \(label.lowercased()) file or click Choose")
                        .font(.system(size: 13, weight: url == nil ? .regular : .medium))
                        .foregroundStyle(url == nil ? Theme.textSecondary : Theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if url != nil, let detail {
                        Text(detail).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                smallButton(url == nil ? "Choose" : "Change", action: choose)
                    .disabled(model.busy)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.containerHigh.opacity(url == nil ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                Theme.outlineVariant, style: StrokeStyle(lineWidth: 1, dash: url == nil ? [4, 4] : [])))
        }
    }
}
