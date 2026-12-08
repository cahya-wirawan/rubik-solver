import SwiftUI

@main
struct RubikSolverApp: App {
    var body: some Scene {
        WindowGroup {
            root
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
            ContentView()
        }
    }
}
