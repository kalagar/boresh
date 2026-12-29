import SwiftUI

/// Covers the window while a short is exporting: a gold ring with how much is
/// done, how much is left and roughly how long that will take.
struct ExportProgressView: View {
    let progress: Double
    let started: Date

    private var percent: Int { Int((min(max(progress, 0), 1) * 100).rounded(.down)) }

    /// Guessed from the speed so far; too early to tell in the first few percent.
    private var timeLeft: String {
        guard progress > 0.05 else { return "Estimating time" }
        let seconds = Date.now.timeIntervalSince(started) * (1 - progress) / progress
        if seconds < 60 { return "About \(max(Int(seconds.rounded()), 1)) s left" }
        return "About \(Int((seconds / 60).rounded(.up))) min left"
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).contentShape(Rectangle())
            VStack(spacing: 20) {
                Text("Exporting Short").font(.system(size: 15, weight: .semibold))
                ZStack {
                    Circle().stroke(Theme.containerHighest, lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(LinearGradient(colors: [Theme.accentLight, Theme.accent],
                                               startPoint: .top, endPoint: .bottom),
                                style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Theme.accent.opacity(0.35), radius: 10)
                        .animation(.linear(duration: 0.2), value: progress)
                    VStack(spacing: 2) {
                        Text("\(percent)%")
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("\(100 - percent)% left")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .frame(width: 168, height: 168)
                Text(timeLeft)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(32)
            .frame(width: 280)
            .box(Theme.container, border: Theme.outlineVariant, radius: 16)
        }
        .foregroundStyle(Theme.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exporting short")
        .accessibilityValue("\(percent) percent. \(timeLeft)")
    }
}
