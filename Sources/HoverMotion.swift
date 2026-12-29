import SwiftUI

/// What a clip card does under the pointer: it springs forward with a gold
/// glow, a light sweeps across it and its crown or medal bounces.
struct HoverMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var sweeps = 0

    func body(content: Content) -> some View {
        content
            .symbolEffect(.bounce, value: reduceMotion ? 0 : sweeps)
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(LinearGradient(colors: [Theme.accentLight, Theme.accent.opacity(0.2), Theme.accent],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: 1.5)
                    .opacity(hovering ? 1 : 0)
            }
            .overlay { if !reduceMotion { sweep } }
            .shadow(color: Theme.accent.opacity(hovering ? 0.35 : 0), radius: 10, y: 4)
            .scaleEffect(hovering && !reduceMotion ? 1.025 : 1)
            .offset(y: hovering && !reduceMotion ? -2 : 0)
            .animation(.spring(response: 0.32, dampingFraction: 0.62), value: hovering)
            .pointerStyle(.link)
            .onHover { inside in
                hovering = inside
                if inside { sweeps += 1 }
            }
    }

    /// A slanted band of light that crosses the card once per visit. It is
    /// only a moving gradient: anything larger than the card would stretch the
    /// card's focus ring with it.
    private var sweep: some View {
        Color.clear
            .keyframeAnimator(initialValue: -0.6, trigger: sweeps) { base, place in
                base.overlay {
                    RoundedRectangle(cornerRadius: 8).fill(LinearGradient(
                        colors: [.clear, Theme.accentLight.opacity(0.22), .clear],
                        startPoint: UnitPoint(x: place, y: 0), endPoint: UnitPoint(x: place + 0.45, y: 0.6)))
                }
            } keyframes: { _ in
                MoveKeyframe(-0.6)
                CubicKeyframe(1.3, duration: 0.75)
            }
            .allowsHitTesting(false)
    }
}
