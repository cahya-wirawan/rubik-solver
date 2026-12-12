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

    /// `-camera-soak MINUTES` (Debug builds) opens the camera pipeline screen and starts a
    /// soak of that length (S3-06).
    private static func cameraSoakMinutes(_ arguments: [String]) -> Double? {
        #if DEBUG
        if let index = arguments.firstIndex(of: "-camera-soak") {
            return arguments.indices.contains(index + 1) ? Double(arguments[index + 1]) ?? 10 : 10
        }
        #endif
        return nil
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
        } else if let soak = Self.cameraSoakMinutes(arguments) {
            #if DEBUG
            NavigationStack { CameraSoakView(autostartMinutes: soak) }
            #else
            let _ = soak  // never reached: the argument is only read in Debug builds
            AppShell()
            #endif
        } else {
            AppShell()
        }
    }
}
