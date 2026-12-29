import SwiftUI

/// Replaces the progress ring once the short is saved.
struct ExportDoneView: View {
    let file: URL
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).contentShape(Rectangle()).onTapGesture(perform: close)
            VStack(spacing: 20) {
                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 84, height: 84)
                    .background(LinearGradient(colors: [Theme.accentLight, Theme.accent],
                                               startPoint: .top, endPoint: .bottom), in: Circle())
                    .shadow(color: Theme.accent.opacity(0.45), radius: 18)
                VStack(spacing: 6) {
                    Text("Your Short is ready").font(.system(size: 17, weight: .semibold))
                    Text(file.lastPathComponent)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                VStack(spacing: 10) {
                    Button { NSWorkspace.shared.open(file) } label: {
                        Label("Play Video", systemImage: "play.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                        Label("Show in Folder", systemImage: "folder.fill")
                            .font(.system(size: 13, weight: .medium))
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(Theme.containerHigh, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.5)))
                            .contentShape(Capsule())
                    }
                }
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
