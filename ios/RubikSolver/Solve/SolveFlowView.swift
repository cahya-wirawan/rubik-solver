import RubikSession
import SwiftUI

/// The Solve destination. What it shows follows the session controller's screen (TDD §5.2),
/// so restoring the session state restores the screen.
struct SolveFlowView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let session = model.session
        NavigationStack {
            Group {
                switch session.state.screen {
                case .home: SolveHomeView()
                case .entry: EntryView()
                case .review: ReviewPlaceholderView()
                case .solving: SolvingView()
                case .player: PlayerView()
                case .solved: SolvedView()
                }
            }
            .background(Tokens.Colors.surface)
        }
        // The demo validates and solves without stopping at review (TDD §2.2).
        .onChange(of: session.state.validation) { _, validation in
            if session.state.screen == .review, session.state.draft?.source == "demo", validation?.valid == true {
                session.send(.confirm)
            }
        }
    }
}

/// The entry screen for the draft's source, with the first-run coach (TDD §2.2) the first
/// time any entry flow opens.
private struct EntryView: View {
    @AppStorage(CoachOverlay.seenKey) private var coachSeen = false
    @State private var showingCoach = false

    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.session.state.draft?.source == "notation" {
                NotationEntryView()
            } else {
                FaceEditorView()
            }
        }
            .onAppear { if !coachSeen { showingCoach = true } }
            .sheet(isPresented: $showingCoach, onDismiss: { coachSeen = true }) { CoachOverlay() }
    }
}

/// Until review (S1-15) lands: shows the cube and lets a valid one be solved.
private struct ReviewPlaceholderView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let state = model.session.state
        VStack(spacing: Tokens.Spacing.unit * 4) {
            if let draft = state.draft { CubeNetView(facelets: draft.facelets) }
            if state.validation == nil { ProgressView() }
        }
        .padding()
    }
}
