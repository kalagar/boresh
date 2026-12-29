import SwiftUI

struct ContentView: View {
    @State private var model = AppModel()

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            divider(Theme.outlineVariant)
            HStack(spacing: 0) {
                clipList
                    .frame(width: 340)
                    .background(Theme.surfaceLow)
                Theme.outlineVariant.opacity(0.5).frame(width: 1)
                player
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.surface)
                Theme.outlineVariant.opacity(0.5).frame(width: 1)
                shortPreview
                    .frame(width: 310)
                    .frame(maxHeight: .infinity)
                    .background(Theme.surfaceLow)
            }
            divider(Theme.outlineVariant.opacity(0.5))
            statusBar
        }
        .background(Theme.surfaceLow)
        .foregroundStyle(Theme.text)
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .frame(minWidth: 1100, minHeight: 780)
    }

    private func divider(_ color: Color) -> some View {
        color.frame(height: 1)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text("Boresh")
                .font(.system(size: 16, weight: .semibold))
                .padding(.leading, 68)  // room for the window's traffic lights
            Spacer()
            fileSlot("Video", icon: "film", name: model.videoURL?.lastPathComponent,
                     detail: model.duration > 0 ? timestamp(model.duration) : nil) { model.chooseVideo() }
            fileSlot("Transcript", icon: "doc.text", name: model.transcriptURL?.lastPathComponent,
                     detail: nil) { model.chooseTranscript() }
            Button { Task { await model.findClips() } } label: {
                Text("Find Clips").padding(.horizontal, 12).padding(.vertical, 6)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.videoURL == nil || model.transcriptURL == nil || model.busy)
        }
        .padding(.horizontal, 20)
        .frame(height: 48)
        .background(Theme.container)
    }

    private func fileSlot(_ label: String, icon: String, name: String?, detail: String?,
                          choose: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            Text("\(label):").foregroundStyle(Theme.textSecondary)
            Text(name ?? "None").lineLimit(1).truncationMode(.middle).frame(maxWidth: 180).fixedSize()
            if let detail {
                Text(detail).font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Theme.outline)
            }
            Button(action: choose) {
                Text(name == nil ? "Choose" : "Change")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.containerHighest, in: RoundedRectangle(cornerRadius: 2))
            }
            .padding(.leading, 4)
            .disabled(model.busy)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .box(Theme.containerHigh, border: Theme.outlineVariant.opacity(0.5), radius: 4)
    }

    // MARK: Clips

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
                    }
                }
            }
            .padding(12)
        }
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
            Text(clip.title)
                .font(Theme.persian(13, .medium))
                .padding(.top, 2)
            Text(clip.reason)
                .font(Theme.persian(12))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help(clip.reason)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .box(selected ? Theme.accent.opacity(0.2) : Theme.container,
             border: selected ? Theme.accent.opacity(0.6) : Theme.outlineVariant.opacity(0.3), radius: 8)
        .contentShape(Rectangle())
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
                .background(selected ? Theme.accent : Theme.containerHighest, in: Circle())
                .accessibilityLabel("Priority \(rank)")
        }
    }

    // MARK: Player

    private var player: some View {
        VStack(spacing: 12) {
            VideoLayer(player: model.player)
                .aspectRatio(16 / 9, contentMode: .fit)
                .background(Theme.surfaceLowest)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.outlineVariant.opacity(0.4)))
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
        }
        .frame(maxWidth: 600)
        .padding(20)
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
        VStack(spacing: 10) {
            ZStack {
                Theme.surfaceLowest
                if model.videoURL != nil {
                    VideoLayer(player: model.player, gravity: .resizeAspectFill, blur: 24)
                        .scaleEffect(1.5)
                        .opacity(0.55)
                    VideoLayer(player: model.player)
                        .scaleEffect(VerticalExport.zoomScale(model.zoom, videoAspect: model.videoAspect))
                        .offset(x: VerticalExport.panOffset(model.shownPan, zoom: model.zoom, videoAspect: model.videoAspect,
                                                            canvas: CGSize(width: 220, height: 391)))
                }
                if let caption = model.currentCaption {
                    Image(decorative: caption, scale: 1).resizable()
                }
            }
            .frame(width: 220, height: 391)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.outlineVariant.opacity(0.5)))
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
                Toggle("Follow my face", isOn: Binding(
                    get: { model.following },
                    set: { on in Task { await model.setFollowing(on) } }))
                    .toggleStyle(.switch)
                    .font(.system(size: 11, weight: .medium))
            }
            .controlSize(.mini)
            .tint(Theme.accent)
            .frame(width: 220)
            .disabled(model.selectedClip == nil || model.busy)
            VStack(spacing: 8) {
                Picker("Captions", selection: $model.captionStyle) {
                    ForEach(CaptionStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .buttonStyle(.bordered)
                Picker("Font", selection: $model.captionFamily) {
                    ForEach(Captions.fontFamilies, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                .buttonStyle(.bordered)
                .disabled(model.captionStyle == .off)
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 220)
            .disabled(model.busy)
            Button { Task { await model.export() } } label: {
                Text("Export Short").frame(width: 220).padding(.vertical, 8)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.selectedClip == nil || model.busy)
        }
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
