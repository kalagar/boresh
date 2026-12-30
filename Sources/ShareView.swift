import SwiftUI

/// The Share button and its menu of places to post to.
struct ShareButton: View {
    let youTube: () -> Void
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.up")
                Text("Share")
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 13, weight: .medium))
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.7)))
            .contentShape(Capsule())
        }
        .popover(isPresented: $open, arrowEdge: .top) {
            Button {
                open = false
                youTube()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "play.rectangle.fill")
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(Theme.container, in: RoundedRectangle(cornerRadius: 4))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("YouTube Shorts").font(.system(size: 13, weight: .medium))
                        Text("Upload and schedule")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(10)
                .frame(width: 220, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.text)
            .background(Theme.containerHigh)
        }
    }
}

/// The sheet that sets what is posted to YouTube and when.
struct ScheduleSheet: View {
    @Bindable var model: AppModel

    var body: some View {
        if let draft = model.share {
            ZStack {
                Color.black.opacity(0.65).contentShape(Rectangle())
                sheet(draft)
            }
        }
    }

    /// A binding into the draft, which exists while the sheet does.
    private func field<Value>(_ path: WritableKeyPath<YouTubeShare.Post, Value>,
                              _ draft: ShareDraft) -> Binding<Value> {
        Binding(get: { model.share?.post[keyPath: path] ?? draft.post[keyPath: path] },
                set: { model.share?.post[keyPath: path] = $0 })
    }

    private func sheet(_ draft: ShareDraft) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Schedule to YouTube Shorts").font(.system(size: 20, weight: .semibold))
            account
            HStack(alignment: .top, spacing: 16) {
                preview(draft)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        label("Title")
                        Spacer()
                        let count = YouTubeShare.clean(draft.post.title).unicodeScalars.count
                        Text("\(count)/\(YouTubeShare.titleLimit)")
                            .font(.system(size: 11)).monospacedDigit()
                            .foregroundStyle(count > YouTubeShare.titleLimit ? .red : Theme.textSecondary)
                    }
                    TextField("Title", text: field(\.title, draft))
                        .textFieldStyle(.plain)
                        .modifier(Input(text: draft.post.title))
                    label("Description").padding(.top, 8)
                    TextEditor(text: field(\.description, draft))
                        .scrollContentBackground(.hidden)
                        .frame(height: 100)
                        .modifier(Input(text: draft.post.description))
                        .accessibilityLabel("Description")
                }
            }
            HStack(alignment: .top, spacing: 0) {
                label("Publish").frame(width: 140, alignment: .leading).padding(.top, 4)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        DatePicker("Date", selection: field(\.publishAt, draft), in: Date.now...,
                                   displayedComponents: .date)
                        DatePicker("Time", selection: field(\.publishAt, draft),
                                   displayedComponents: .hourAndMinute)
                    }
                    .labelsHidden()
                    Text("Uploads as private and goes public at this time (your Mac's time zone).")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            HStack(spacing: 0) {
                label("Made for kids").frame(width: 140, alignment: .leading)
                Picker("Made for kids", selection: field(\.madeForKids, draft)) {
                    Text("No").tag(false)
                    Text("Yes").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Theme.outlineVariant.frame(height: 1)
            footer(draft)
        }
        .tint(Theme.accent)
        .padding(30)
        .frame(width: 560)
        .box(Theme.container, border: Theme.outlineVariant, radius: 12)
    }

    private var account: some View {
        HStack(spacing: 12) {
            if let channel = model.channel {
                AsyncImage(url: channel.picture) { $0.resizable().scaledToFill() } placeholder: {
                    Theme.containerHighest
                }
                .frame(width: 32, height: 32)
                .clipShape(Circle())
                Text(channel.name).font(.system(size: 13, weight: .medium))
                Spacer()
                action("Disconnect", model.disconnectYouTube)
            } else if model.signInTask != nil {
                ProgressView().controlSize(.small)
                Text("Waiting for you to allow Boresh in your browser.").font(.system(size: 13))
                Spacer()
                action("Cancel") { model.signInTask?.cancel() }
            } else if model.hasYouTubeClient {
                Text("Not connected to a channel").font(.system(size: 13))
                Spacer()
                action("Connect YouTube", model.connectYouTube)
            } else {
                Text("Add your Google client file first (see the README).").font(.system(size: 13))
                Spacer()
                action("Choose File…", model.chooseYouTubeClient)
            }
        }
        .frame(height: 32)
        .padding(14)
        .box(Theme.containerHigh, border: Theme.outlineVariant, radius: 8)
    }

    private func action(_ title: String, _ run: @escaping () -> Void) -> some View {
        Button(title, action: run)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Theme.accentLight)
    }

    private func preview(_ draft: ShareDraft) -> some View {
        Theme.surfaceLowest
            .frame(width: 120, height: 213)
            .overlay {
                if let picture = draft.preview { Image(nsImage: picture).resizable().scaledToFill() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .bottomTrailing) {
                Text(Duration.seconds((draft.clip.end - draft.clip.start).rounded())
                    .formatted(.time(pattern: .minuteSecond)))
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                    .padding(6)
            }
    }

    private func footer(_ draft: ShareDraft) -> some View {
        HStack(spacing: 12) {
            Text(draft.error ?? "")
                .font(.system(size: 12))
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: model.closeShare) {
                Text("Cancel")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .overlay(Capsule().strokeBorder(Theme.outlineVariant))
                    .contentShape(Capsule())
            }
            .keyboardShortcut(.cancelAction)
            Button { Task { await model.scheduleUpload() } } label: {
                Text("Upload & Schedule").padding(.horizontal, 24).padding(.vertical, 10)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.channel == nil || model.busy)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textSecondary)
    }

    private struct Input: ViewModifier {
        let text: String

        func body(content: Content) -> some View {
            content
                .font(Theme.persian(13))
                // In a right-to-left block, "leading" is the right edge.
                .environment(\.layoutDirection, text.isRightToLeft ? .rightToLeft : .leftToRight)
                .padding(10)
                .box(Theme.containerHigh, border: Theme.outlineVariant, radius: 6)
        }
    }
}

/// Replaces the upload ring once YouTube has the short.
struct ScheduledView: View {
    let scheduled: AppModel.Scheduled
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).contentShape(Rectangle()).onTapGesture(perform: close)
            VStack(spacing: 20) {
                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 84, height: 84)
                    .background(Theme.accent, in: Circle())
                    .shadow(color: Theme.accent.opacity(0.45), radius: 18)
                VStack(spacing: 6) {
                    Text("Your Short is scheduled").font(.system(size: 17, weight: .semibold))
                    Text(scheduled.publishAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                if let warning = scheduled.warning {
                    Text(warning)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                }
                Button { NSWorkspace.shared.open(YouTubeShare.studio(scheduled.video)) } label: {
                    Text("Open in YouTube Studio").frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Done", action: close)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(28)
            .frame(width: 320)
            .box(Theme.container, border: Theme.outlineVariant, radius: 16)
        }
        .foregroundStyle(Theme.text)
        .buttonStyle(.plain)
    }
}
