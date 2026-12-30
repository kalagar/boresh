import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

@main
struct BoreshApp: App {
    @State private var model = AppModel()

    /// YouTube's pictures above 1080p are VP9, which macOS only decodes when asked.
    init() { VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9) }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .preferredColorScheme(.dark)
                // Opening a project reuses this window.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        // Replaces New Window: two windows would write the same project.
        .commands { CommandGroup(replacing: .newItem) { projectCommands } }
    }

    @ViewBuilder private var projectCommands: some View {
        Button("Open Project…") { model.chooseProject() }
            .keyboardShortcut("o")
            .disabled(model.busy)
        Menu("Open Recent") {
            ForEach(model.recentProjects, id: \.self) { folder in
                Button(folder.deletingPathExtension().lastPathComponent) { model.open(project: folder) }
            }
        }
        .disabled(model.busy || model.recentProjects.isEmpty)
        Button("All Projects") { model.showProjects() }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(model.busy)
        Divider()
        Button("Move Project…") { model.project.map { model.moveProject($0.folder) } }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(model.busy || model.project == nil)
        Button("Show Project in Finder") { model.project.map { model.showInFinder($0.folder) } }
            .disabled(model.project == nil)
    }
}

extension UTType {
    /// Declared in project.yml.
    static let boreshProject = UTType(exportedAs: "com.kalagar.boresh.project")
}
