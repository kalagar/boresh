import AVFoundation
import SwiftUI

/// Every project, newest first. Design: Stitch "Boresh — Projects".
struct ProjectsView: View {
    let folders: [URL]
    /// The project open now, outlined in gold.
    let current: URL?
    /// Why the last action failed.
    let message: String
    let newVideo: () -> Void
    let openOther: () -> Void
    let open: (URL) -> Void
    let move: (URL) -> Void
    let reveal: (URL) -> Void
    let remove: (URL) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Theme.outlineVariant.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Projects").font(.system(size: 26, weight: .bold))
                    if !message.isEmpty {
                        Text(message).font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .textSelection(.enabled)
                    }
                    if folders.isEmpty {
                        Text("A video becomes a project once its clips are found.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 20,
                                                 alignment: .top)],
                              alignment: .leading, spacing: 20) {
                        ForEach(folders, id: \.self) { folder in
                            ProjectCard(folder: folder,
                                        current: folder.standardizedFileURL.path == current?.standardizedFileURL.path,
                                        open: { open(folder) }, move: { move(folder) },
                                        reveal: { reveal(folder) }, remove: { remove(folder) })
                        }
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.surface)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 36)
                .accessibilityLabel("Boresh")
            Spacer()
            Button("Open Project…", action: openOther)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Button(action: newVideo) {
                Text("New video").padding(.horizontal, 16).padding(.vertical, 6)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)  // below the window buttons
        .padding(.bottom, 8)
    }
}

private struct ProjectCard: View {
    let folder: URL
    let current: Bool
    let open, move, reveal, remove: () -> Void

    private struct Details {
        var clips = 0
        var missing = false
        var length: Double?
        var picture: NSImage?
    }

    @State private var details: Details?
    @State private var hovering = false

    /// The project's name without the video id a YouTube download adds.
    private var title: String {
        folder.deletingPathExtension().lastPathComponent
            .replacing(/\s\[[A-Za-z0-9_-]{11}\]/, with: "")
    }

    var body: some View {
        VStack(spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(Theme.persian(16, .semibold))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    // In a right-to-left block, "leading" is the right edge.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, title.isRightToLeft ? .rightToLeft : .leftToRight)
                HStack {
                    Text(summary)
                    Spacer()
                    if let date = RecentProjects.opened(folder) {
                        Text("Opened \(date.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "en_US"))))")
                    }
                }
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            }
            .padding(16)
        }
        .background(Theme.container)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
            current ? Theme.accent : hovering ? Theme.outline : Theme.outlineVariant))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityAction(named: "Open", open)
        .overlay(alignment: .topTrailing) { options }
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .task(id: folder) { await load() }
    }

    private var picture: some View {
        Theme.containerHigh
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if details?.missing == true {
                    VStack(spacing: 10) {
                        Label("Video not found", systemImage: "exclamationmark.triangle")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(hex: 0xF59E0B))
                        // Opening asks where the video is.
                        Button(action: open) {
                            Text("Locate…")
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .box(Theme.containerHighest, border: Theme.outlineVariant, radius: 4)
                        }
                    }
                } else if let image = details?.picture {
                    Image(nsImage: image).resizable().scaledToFill()
                        .allowsHitTesting(false)
                } else {
                    Image(systemName: "film").font(.system(size: 24)).foregroundStyle(Theme.outline)
                }
            }
            .clipped()
    }

    private var options: some View {
        Menu {
            actions
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 28, height: 28)
                .box(Theme.containerHigh, border: Theme.outlineVariant, radius: 4)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(10)
        .opacity(hovering ? 1 : 0)
        .accessibilityLabel("Project options")
    }

    @ViewBuilder private var actions: some View {
        Button("Open", action: open)
        Button("Move Project…", action: move)
        Button("Show in Finder", action: reveal)
        Divider()
        Button("Remove from list", role: .destructive, action: remove)
    }

    private var summary: String {
        guard let details else { return " " }
        let clips = "\(details.clips) clip\(details.clips == 1 ? "" : "s")"
        guard let length = details.length else { return clips }
        let time = Duration.seconds(length)
        return "\(clips) · " + (length < 3600 ? time.formatted(.time(pattern: .minuteSecond))
            : time.formatted(.time(pattern: .hourMinuteSecond)))
    }

    private func load() async {
        guard let project = try? Project.read(folder) else { return }
        var found = Details(clips: project.clips.count,
                            missing: !FileManager.default.fileExists(atPath: project.video.path))
        details = found
        guard !found.missing else { return }
        found.length = try? await AVURLAsset(url: project.video).load(.duration).seconds
        details = found
        if let data = try? await Thumbnail.frame(of: project.video, at: project.clips.first?.start ?? 0) {
            found.picture = NSImage(data: data)
            details = found
        }
    }
}
