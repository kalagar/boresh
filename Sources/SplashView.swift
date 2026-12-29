import SwiftUI

/// The app icon turning into the logo while the app opens. Click to skip.
struct SplashView: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var turned = false

    var body: some View {
        ZStack {
            Theme.surface
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 160, height: 160)
                .opacity(shown && !turned ? 1 : 0)
                .scaleEffect(reduceMotion ? 1 : turned ? 0.6 : shown ? 1 : 0.85)
                .offset(x: turned && !reduceMotion ? -130 : 0)
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 420)
                .opacity(turned ? 1 : 0)
                .offset(x: turned || reduceMotion ? 0 : 60)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: done)
        .accessibilityLabel("Boresh")
        .task {
            withAnimation(.easeOut(duration: 0.4)) { shown = true }
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.easeInOut(duration: 0.6)) { turned = true }
            try? await Task.sleep(for: .seconds(1.3))
            done()
        }
    }
}
