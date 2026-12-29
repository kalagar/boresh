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
            .dropDestination(for: URL.self) { urls, _ in model.drop(urls) }
            .disabled(model.busy)
            HStack(spacing: 8) {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.status)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
            .font(.system(size: 12))
            .frame(minHeight: 32)
            if let back {
                Button("Back to clips", action: back)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .disabled(model.busy)
            }
        }
        .frame(width: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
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
                Button(action: choose) {
                    Text(url == nil ? "Choose" : "Change")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .box(Theme.containerHighest, border: Theme.outlineVariant, radius: 8)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.containerHigh.opacity(url == nil ? 0.4 : 1), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                Theme.outlineVariant, style: StrokeStyle(lineWidth: 1, dash: url == nil ? [4, 4] : [])))
        }
    }
}
