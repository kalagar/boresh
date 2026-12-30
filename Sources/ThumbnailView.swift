import SwiftUI

/// The thumbnail of a clip, with buttons to generate and download it.
struct ThumbnailView: View {
    /// The stored picture, nil until one has been generated.
    let file: URL?
    let busy: Bool
    /// When drawing of this clip's picture began, nil unless it is under way.
    let started: Date?
    let generate: () -> Void
    let download: () -> Void
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 8) {
            Text("Thumbnail")
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            picture
            if let started {
                // Codex reports no progress, so show the time passed.
                Text("Drawing \(Text(started, style: .timer))")
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Button(file == nil ? "Generate" : "Regenerate", action: generate)
                    .foregroundStyle(busy ? Theme.outline : Theme.accentLight)
                    .disabled(busy)
                    .help("Codex draws it from the frame you paused on. This uses your Codex quota.")
            }
            if file != nil {
                Button("Download", action: download)
                    .foregroundStyle(Theme.accentLight)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .padding(16)
        .frame(width: 128)
        .frame(maxHeight: .infinity, alignment: .top)
        .box(Theme.container, border: Theme.outlineVariant.opacity(0.4), radius: 8)
        .task(id: file) { image = file.flatMap { NSImage(contentsOf: $0) } }
    }

    private var picture: some View {
        ZStack {
            Theme.surfaceLowest
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.outline)
                    .opacity(started == nil ? 1 : 0)
            }
            if started != nil {
                // Dims an earlier picture so the spinner stands out on it.
                Theme.surfaceLowest.opacity(0.65)
                ProgressView()
                    .controlSize(.regular)
                    .tint(Theme.accent)
                    .environment(\.colorScheme, .dark)
                    .accessibilityLabel("Generating thumbnail")
            }
        }
        .frame(width: 96, height: 96 * 16 / 9)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        // Opens it large in the default image viewer.
        .onTapGesture { if let file { NSWorkspace.shared.open(file) } }
        .accessibilityLabel(file == nil ? "No thumbnail yet" : "Open thumbnail")
    }
}
