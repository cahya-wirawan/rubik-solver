import SwiftUI

@main
struct RubikSolverApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .tint(Tokens.Colors.accent)
        }
    }

    /// `-preview-tokens` opens the token preview directly (used for theme screenshots).
    /// `-preview-renderer` opens the renderer spike; add `-renderer-autoplay` to start the
    /// scripted playback immediately.
    @ViewBuilder private var root: some View {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-preview-tokens") {
            NavigationStack { TokenPreviewView() }
        } else if arguments.contains("-preview-renderer") {
            NavigationStack { RendererSpikeView(autoplay: arguments.contains("-renderer-autoplay")) }
        } else {
            AppShell()
        }
    }
}
