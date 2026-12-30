import AppKit
import SwiftUI

/// The suggested title and description of a clip, each ready to copy.
struct PostTextView: View {
    let clip: Clip
    let busy: Bool
    let generate: () -> Void
    /// The text last copied, to confirm it on its button.
    @State private var copied: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header("Suggested title", copying: clip.title)
            content(clip.title, size: 14, weight: .medium)
            Theme.outlineVariant.frame(height: 1)
            if let text = clip.postDescription, !text.isEmpty {
                header("Suggested description", copying: text)
                ScrollView { content(text, size: 12) }
                    .frame(height: 88)
            } else {
                Text("This clip has no description yet.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
            Button(clip.postDescription == nil ? "Generate with Codex" : "Regenerate with Codex",
                   action: generate)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(busy ? Theme.outline : Theme.accentLight)
                .disabled(busy)
        }
        .padding(16)
        .box(Theme.container, border: Theme.outlineVariant.opacity(0.4), radius: 8)
    }

    private func header(_ label: String, copying text: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.textSecondary)
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = text
            } label: {
                Label(copied == text ? "Copied" : "Copy",
                      systemImage: copied == text ? "checkmark" : "doc.on.doc")
            }
            .foregroundStyle(Theme.accentLight)
            .accessibilityLabel("Copy \(label.lowercased())")
        }
        .font(.system(size: 11, weight: .medium))
    }

    private func content(_ text: String, size: CGFloat, weight: Font.Weight = .regular) -> some View {
        Text(text)
            .font(Theme.persian(size, weight))
            .textSelection(.enabled)
            .multilineTextAlignment(.leading)
            // In a right-to-left block, "leading" is the right edge.
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, text.isRightToLeft ? .rightToLeft : .leftToRight)
    }
}
