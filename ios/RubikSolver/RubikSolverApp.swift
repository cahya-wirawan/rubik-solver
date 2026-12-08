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
    @ViewBuilder private var root: some View {
        if ProcessInfo.processInfo.arguments.contains("-preview-tokens") {
            NavigationStack { TokenPreviewView() }
        } else {
            ContentView()
        }
    }
}
