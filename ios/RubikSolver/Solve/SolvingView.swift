import SwiftUI

/// Solving (TDD §2.3): progress with Cancel always available. S1-16 adds "Still working"
/// after 1 s and retry.
struct SolvingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Tokens.Spacing.unit * 6) {
            if let draft = model.session.state.draft {
                CubeNetView(facelets: draft.facelets, stickerSize: 14).accessibilityHidden(true)
            }
            ProgressView { Text(Strings.solvingTitle) }
            Button(Strings.solvingCancel, role: .cancel) { model.session.send(.cancel) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("solving.cancel")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(Text(Strings.solvingTitle))
        .navigationBarTitleDisplayMode(.inline)
    }
}
