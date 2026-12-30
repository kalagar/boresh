import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @AppStorage("leftWidth") private var leftWidth = 340.0
    @AppStorage("rightWidth") private var rightWidth = 310.0
    @State private var windowWidth = 1280.0
    @State private var widthAtDragStart: Double?
    @State private var captionAtDragStart: (line: Double, offset: CGSize)?
    @State private var frameBeforeFill: NSRect?
    @State private var startingOver = false
    @State private var splash = true

    private static let panelMin = 260.0, panelMax = 560.0, playerMin = 440.0

    /// The saved widths, squeezed when the window is too narrow for them.
    private var panels: (left: Double, right: Double) {
        func clamp(_ width: Double, _ room: Double) -> Double {
            min(max(width, Self.panelMin), max(min(room, Self.panelMax), Self.panelMin))
        }
        let left = clamp(leftWidth, windowWidth - Self.playerMin - Self.panelMin)
        return (left, clamp(rightWidth, windowWidth - Self.playerMin - left))
    }

    var body: some View {
        ZStack {
            if model.showingProjects {
                projects
            } else if startingOver || model.clips.isEmpty {
                StartView(model: model,
                          back: model.clips.isEmpty ? nil : { startingOver = false })
            } else {
                mainWindow
            }
            ScheduleSheet(model: model)
            if let progress = model.exportProgress {
                ExportProgressView(title: model.progressTitle, progress: progress, started: model.exportStarted)
                    .transition(.opacity)
            } else if let file = model.exported {
                ExportDoneView(file: file) { model.exported = nil }
                    .transition(.opacity)
            } else if let scheduled = model.scheduled {
                ScheduledView(scheduled: scheduled) { model.scheduled = nil }
            }
            if splash {
                SplashView { withAnimation(.easeOut(duration: 0.3)) { splash = false } }
                    .transition(.opacity)
            }
        }
        // With no toolbar, the top edge is where a double-click fills the screen.
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: 28)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { toggleFill() }
        }
        .foregroundStyle(Theme.text)
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .frame(minWidth: 1100, minHeight: 700)
        .onChange(of: model.clips.map(\.id)) { startingOver = false }
        .onChange(of: model.opened) { startingOver = false }
        .task(id: model.clips.map(\.id)) { await model.checkPublished() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.checkPublished() }
        }
        // A project double-clicked in Finder.
        .onOpenURL { model.open(project: $0) }
    }

    private var projects: some View {
        ProjectsView(
            folders: model.recentProjects, current: model.project?.folder, message: model.status,
            newVideo: {
                startingOver = true
                model.hideProjects()
            },
            openOther: model.chooseProject,
            open: { folder in
                // The open project is only hidden, not read again.
                if folder.standardizedFileURL.path == model.project?.folder.standardizedFileURL.path,
                   !model.clips.isEmpty {
                    startingOver = false
                    model.hideProjects()
                } else {
                    model.open(project: folder)
                }
            },
            move: model.moveProject, reveal: model.showInFinder, remove: model.removeFromList)
    }

    private var mainWindow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    brand
                    divider(Theme.outlineVariant)
                    clipList
                        .overlay(alignment: .bottomTrailing) { newVideoButton }
                }
                .frame(width: panels.left)
                .background(Theme.surfaceLow)
                resizeHandle($leftWidth, shown: panels.left, direction: 1)
                player
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.surface)
                resizeHandle($rightWidth, shown: panels.right, direction: -1)
                shortPreview
                    .frame(width: panels.right)
                    .frame(maxHeight: .infinity)
                    .background(Theme.surfaceLow)
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { windowWidth = $0 }
            divider(Theme.outlineVariant)
            statusBar
        }
    }

    private var newVideoButton: some View {
        Button { startingOver = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 56, height: 56)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        }
        .padding(16)
        .help("New video")
        .accessibilityLabel("New video")
        .disabled(model.busy)
    }

    private func divider(_ color: Color) -> some View {
        color.frame(height: 1)
    }

    /// A divider that drags the panel beside it. Double-click restores its width.
    private func resizeHandle(_ width: Binding<Double>, shown: Double, direction: Double) -> some View {
        Theme.outlineVariant.opacity(0.5)
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .onTapGesture(count: 2) { width.wrappedValue = direction > 0 ? 340 : 310 }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let start = widthAtDragStart ?? shown
                            widthAtDragStart = start
                            width.wrappedValue = min(max(start + direction * value.translation.width,
                                                         Self.panelMin), Self.panelMax)
                        }
                        .onEnded { _ in widthAtDragStart = nil })
            }
            .zIndex(1)
    }

    /// Grows the window over the whole desktop, short of full screen, and back.
    private func toggleFill() {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible),
              let area = window.screen?.visibleFrame else { return }
        if window.frame == area, let previous = frameBeforeFill {
            window.setFrame(previous, display: true, animate: true)
        } else {
            frameBeforeFill = window.frame
            window.setFrame(area, display: true, animate: true)
        }
    }

    // MARK: Clips

    private var brand: some View {
        Button { model.showProjects() } label: { logo }
            .help("All projects")
            .accessibilityLabel("All projects")
            .disabled(model.busy)
    }

    private var logo: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(maxHeight: 60)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.bottom, 8)
            .padding(.top, 36)  // below the window buttons
    }

    private var clipList: some View {
        ScrollView {
            VStack(spacing: 8) {
                if model.clips.isEmpty {
                    Text("Choose a video and its transcript, then press Find Clips.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 24)
                }
                ForEach(Array(model.clips.enumerated()), id: \.element.id) { index, clip in
                    Button { model.select(clip) } label: {
                        clipCard(clip, number: index + 1, selected: clip.id == model.selection)
                            .modifier(HoverMotion())
                    }
                }
            }
            .padding(12)
            .padding(.bottom, 76)  // so the last card can scroll clear of the plus button
        }
        .frame(maxHeight: .infinity)
    }

    private func clipCard(_ clip: Clip, number: Int, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                rankBadge(number, selected: selected)
                Text("\(timestamp(clip.start)) – \(timestamp(clip.end))")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Text("\(Int((clip.end - clip.start).rounded())) s")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? Theme.accentLight : Theme.textSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(selected ? Theme.accent.opacity(0.25) : Theme.containerHighest,
                                in: RoundedRectangle(cornerRadius: 2))
            }
            .monospacedDigit()
            .foregroundStyle(selected ? Theme.text : Theme.textSecondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(clip.title)
                    .font(Theme.persian(13, .medium))
                    .padding(.top, 2)
                Text(clip.reason)
                    .font(Theme.persian(12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .help(clip.reason)
            }
            // In a right-to-left block, "leading" is the right edge.
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, clip.title.isRightToLeft ? .rightToLeft : .leftToRight)
            if let upload = clip.upload { uploadMark(upload) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .box(selected ? Theme.accent.opacity(0.2) : Theme.container,
             border: selected ? Theme.accent.opacity(0.6) : Theme.outlineVariant.opacity(0.3), radius: 8)
        .contentShape(Rectangle())
    }

    /// Green once YouTube shows the short to everyone, yellow until then.
    private func uploadMark(_ upload: Clip.Upload) -> some View {
        let when = upload.publishAt.formatted(date: .abbreviated, time: .shortened)
        let due = upload.publishAt <= .now
        return Label(upload.published ? "Published · \(when)"
                        : due ? "Not public yet · \(when)" : "Scheduled · \(when)",
                     systemImage: "checkmark.circle.fill")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(upload.published ? Theme.published : Theme.accent)
            .padding(.top, 2)
    }

    /// A crown for the clip to post first, medals for second and third.
    @ViewBuilder
    private func rankBadge(_ rank: Int, selected: Bool) -> some View {
        let awards: [(symbol: String, color: Color)] = [
            ("crown.fill", Color(hex: 0xFFC53D)),  // gold
            ("medal.fill", Color(hex: 0xC9D1DC)),  // silver
            ("medal.fill", Color(hex: 0xD38B5D)),  // bronze
        ]
        if rank <= awards.count {
            let award = awards[rank - 1]
            Image(systemName: award.symbol)
                .font(.system(size: 12))
                .foregroundStyle(award.color)
                .frame(width: 20, height: 20)
                .background(award.color.opacity(0.18), in: Circle())
                .help("Priority \(rank)")
                .accessibilityLabel("Priority \(rank)")
        } else {
            Text("\(rank)")
                .font(.system(size: 11, weight: .medium))
                .frame(width: 20, height: 20)
                .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                .background(selected ? Theme.accent : Theme.containerHighest, in: Circle())
                .accessibilityLabel("Priority \(rank)")
        }
    }

    // MARK: Player

    private var player: some View {
        VStack(spacing: 12) {
            VideoLayer(player: model.player)
                .aspectRatio(model.videoAspect, contentMode: .fit)
                .background(Theme.surfaceLowest)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.outlineVariant.opacity(0.4)))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 12) {
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 32, height: 32)
                        .background(Theme.containerHighest, in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                Text(timestamp(model.currentTime))
                scrubber
                Text(timestamp(model.selectedClip?.end ?? model.duration))
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .padding(.horizontal, 16).padding(.vertical, 12)
            .box(Theme.container, border: Theme.outlineVariant.opacity(0.4), radius: 8)
            .disabled(model.videoURL == nil)
            if let clip = model.selectedClip {
                HStack(alignment: .top, spacing: 12) {
                    PostTextView(clip: clip, busy: model.busy) { Task { await model.writePostText() } }
                    ThumbnailView(file: clip.thumbnail.map(model.thumbnailURL), busy: model.busy,
                                  started: model.thumbnailInProgress.flatMap { $0.clip == clip.id ? $0.started : nil },
                                  generate: { Task { await model.makeThumbnail() } },
                                  download: model.downloadThumbnail)
                }
                // Both cards take the height of the taller one, no more.
                .fixedSize(horizontal: false, vertical: true)
                .id(clip.id)  // a new clip starts scrolled to the top
            }
        }
        .padding(16)
    }

    /// Shows the clip with some video either side, so its start and end are visible.
    private var scrubber: some View {
        let window = model.scrubRange
        let length = max(window.upperBound - window.lowerBound, 0.001)
        func position(_ time: Double) -> Double {
            min(max((time - window.lowerBound) / length, 0), 1)
        }
        let start = position(model.selectedClip?.start ?? window.lowerBound)
        let end = position(model.selectedClip?.end ?? window.upperBound)
        let now = position(model.currentTime)

        return GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Theme.containerHighest
                Theme.accent.opacity(0.35)
                    .frame(width: width * (end - start)).offset(x: width * start)
                Capsule().fill(Theme.accent)
                    .frame(width: width * max(now - start, 0)).offset(x: width * start)
            }
            .frame(height: 6)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                model.seek(to: window.lowerBound + length * min(max(value.location.x / width, 0), 1))
            })
        }
        .frame(height: 20)
    }

    // MARK: Short preview

    private var shortPreview: some View {
        // Drawn once per update; the picture and its drag area both use it.
        let caption = model.currentCaption
        return VStack(spacing: 10) {
            GeometryReader { geo in
                ZStack {
                    Theme.surfaceLowest
                    if model.videoURL != nil {
                        VideoLayer(player: model.player, gravity: .resizeAspectFill, blur: 24)
                            .scaleEffect(1.5)
                            .opacity(0.55)
                        VideoLayer(player: model.player)
                            .scaleEffect(VerticalExport.zoomScale(model.zoom, videoAspect: model.videoAspect))
                            .offset(x: VerticalExport.panOffset(model.shownPan, zoom: model.zoom,
                                                                videoAspect: model.videoAspect, canvas: geo.size))
                    }
                    if let caption {
                        Image(decorative: caption.picture, scale: 1).resizable()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.outlineVariant.opacity(0.5)))
                // Clipping hides the enlarged video but leaves it catching the
                // pointer over the neighbouring column.
                .allowsHitTesting(false)
                .overlay(alignment: .topLeading) {
                    if let caption { captionHandle(caption.area, line: caption.line, offset: caption.offset,
                                      scale: geo.size.width / VerticalExport.size.width) }
                }
            }
            .aspectRatio(9 / 16, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 4) {
                framingHeader("Zoom", value: "\(Int((zoomPercent).rounded()))%",
                              reset: "Fit", canReset: model.zoom != 0) { model.zoom = 0 }
                Slider(value: $model.zoom, in: 0...1)
                    .accessibilityLabel("Zoom")
                framingHeader("Position", value: positionText, reset: "Center",
                              canReset: model.pan != 0 && !model.following) { model.pan = 0 }
                Slider(value: $model.pan, in: -1...1)
                    .accessibilityLabel("Position")
                    .disabled(!canPan || model.following)
                HStack {
                    Text("Follow my face")
                    Spacer()
                    Toggle("Follow my face", isOn: Binding(
                        get: { model.following },
                        set: { on in Task { await model.setFollowing(on) } }))
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
                .font(.system(size: 11, weight: .medium))
            }
            .controlSize(.mini)
            .tint(Theme.accent)
            .disabled(model.selectedClip == nil || model.busy)
            VStack(spacing: 8) {
                Dropdown("Captions", value: model.captionStyle.rawValue) {
                    Picker("Captions", selection: $model.captionStyle) {
                        ForEach(CaptionStyle.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
                Dropdown("Font", value: model.captionFamily) {
                    Picker("Font", selection: $model.captionFamily) {
                        ForEach(Captions.fontFamilies, id: \.self) { Text($0).tag($0) }
                    }
                }
                .disabled(model.captionStyle == .off)
                if !model.audioTracks.isEmpty {
                    let current = model.audioTrack ?? model.audioTracks[0].id
                    Dropdown("Audio", value: model.audioTracks.first { $0.id == current }?.name ?? "") {
                        Picker("Audio", selection: Binding(get: { current }, set: { model.audioTrack = $0 })) {
                            ForEach(model.audioTracks) { Text($0.name).tag($0.id) }
                        }
                    }
                }
            }
            .disabled(model.busy)
            Button { Task { await model.export() } } label: {
                Text("Export Short").frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.selectedClip == nil || model.busy)
            ShareButton(youTube: model.shareToYouTube)
                .disabled(model.selectedClip == nil || model.busy)
        }
        .padding(16)
    }

    /// An invisible area over the caption that drags this one line. Double-click puts it back.
    private func captionHandle(_ area: CGRect, line: Double, offset: CGSize, scale: CGFloat) -> some View {
        let size = VerticalExport.size
        let shown = area.intersection(CGRect(origin: .zero, size: size))
        return Color.clear
            .frame(width: shown.width * scale, height: shown.height * scale)
            .contentShape(Rectangle())
            .pointerStyle(captionAtDragStart == nil ? .grabIdle : .grabActive)
            .help("Drag to move this caption. Double-click to put it back.")
            .onTapGesture(count: 2) { model.moveCaption(line, to: nil) }
            // Global: the area moves with the caption while it is dragged.
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    // From where it is drawn, which the frame's edges may have limited.
                    // Paused, so the line being dragged stays on screen.
                    if captionAtDragStart == nil { model.player.pause() }
                    let drag = captionAtDragStart
                        ?? (line, CGSize(width: offset.width, height: area.minY - Captions.bottomMargin))
                    captionAtDragStart = drag
                    let start = drag.offset
                    let x = min(max(start.width + value.translation.width / scale, -size.width / 4), size.width / 4)
                    let y = min(max(start.height - value.translation.height / scale, -Captions.bottomMargin),
                                size.height - area.height - Captions.bottomMargin)
                    // Sticks to the middle when close to it.
                    model.moveCaption(drag.line, to: CGSize(width: abs(x) < 30 ? 0 : x, height: y))
                }
                .onEnded { _ in captionAtDragStart = nil })
            .offset(x: shown.minX * scale, y: (size.height - shown.maxY) * scale)
            .disabled(model.busy)
    }

    private func framingHeader(_ label: String, value: String, reset: String, canReset: Bool,
                               action: @escaping () -> Void) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textSecondary)
            Text(value).monospacedDigit()
            Spacer()
            Button(reset, action: action)
                .foregroundStyle(canReset ? Theme.accentLight : Theme.outline)
                .disabled(!canReset)
        }
        .font(.system(size: 11, weight: .medium))
    }

    private var zoomPercent: Double {
        100 * VerticalExport.zoomScale(model.zoom, videoAspect: model.videoAspect)
    }

    private var canPan: Bool {
        VerticalExport.panOffset(-1, zoom: model.zoom, videoAspect: model.videoAspect,
                                 canvas: CGSize(width: 220, height: 391)) != 0
    }

    private var positionText: String {
        let value = Int((model.shownPan * 100).rounded())
        return value == 0 ? "Center" : "\(value < 0 ? "Left" : "Right") \(abs(value))"
    }

    // MARK: Status

    private var statusBar: some View {
        HStack(spacing: 8) {
            if model.busy { ProgressView().controlSize(.mini) }
            Text(model.status)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .textSelection(.enabled)
                .help(model.status)
            Spacer()
            if let link = model.videoURL.flatMap(YouTube.source) {
                Text(link)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
                CopyButton(text: link)
                    .font(.system(size: 11, weight: .medium))
                    .help("Copy the original video link")
                    .id(link)  // another video starts without the "Copied" pill
            }
        }
        .padding(.horizontal, 20)
        .frame(height: 28)
        .background(Theme.container)
    }

    private func timestamp(_ seconds: Double) -> String {
        let duration = Duration.seconds(seconds.rounded(.down))
        return seconds < 3600
            ? duration.formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
            : duration.formatted(.time(pattern: .hourMinuteSecond))
    }
}
