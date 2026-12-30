import AppKit
import SwiftUI

/// Copies a text. Under the pointer the icon springs up, tilts and wiggles
/// inside a gold circle; after a click a "Copied" pill floats above it.
struct CopyButton: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var visits = 0
    @State private var copies = 0
    @State private var copied = false

    var body: some View {
        Button(action: copy) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 13, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.wiggle, value: reduceMotion ? 0 : visits)
                .scaleEffect(hovering && !reduceMotion ? 1.25 : 1)
                .rotationEffect(.degrees(hovering && !reduceMotion ? -10 : 0))
                .frame(width: 26, height: 26)
                .background(Theme.accent.opacity(hovering ? 0.14 : 0), in: Circle())
                .overlay(Circle().strokeBorder(Theme.accent.opacity(hovering ? 0.6 : 0)))
                .shadow(color: Theme.accent.opacity(hovering ? 0.35 : 0), radius: 6)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accentLight)
        .pointerStyle(.link)
        .help("Copy")
        .onHover { inside in
            hovering = inside
            if inside { visits += 1 }
        }
        .overlay(alignment: .top) {
            if copied {
                Text("Copied")
                    .fixedSize()
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.accent, in: Capsule())
                    .offset(y: -22)
                    .transition(reduceMotion ? .opacity : .offset(y: 12).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: copied)
        // Restarted by every click, so the pill stays for the full time after the last one.
        .task(id: copies) {
            guard copied, (try? await Task.sleep(for: .seconds(1.4))) != nil else { return }
            copied = false
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        copies += 1
        AccessibilityNotification.Announcement("Copied").post()
    }
}
