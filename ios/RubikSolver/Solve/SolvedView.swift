import SwiftUI

/// Solved (TDD §2.3): a brief celebration (a static badge with Reduce Motion), the move count,
/// the finished cube, save confirmation, Share and New solve. Learn this method arrives with the Learn tab.
struct SolvedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrated = false

    var body: some View {
        let player = model.session.state.player
        let moves = player?.moves ?? []
        let saved = model.store != nil && model.store?.lastError == nil
        ScrollView {
        VStack(spacing: Tokens.Spacing.unit * 5) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(Tokens.Colors.success)
                .scaleEffect(celebrated || reduceMotion ? 1 : 0.4)
                .rotationEffect(.degrees(celebrated || reduceMotion ? 0 : -30))
                .accessibilityHidden(true)
            Text(Strings.solvedTitle).font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text(Strings.solvedMoves(moves.count)).foregroundStyle(Tokens.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // The finished cube, as the player showed it: 3D (turn it, or show the hidden
            // faces) or the net when 3D is off.
            if let player, let finished = CubeMath.state(from: player.start, moves: moves, count: moves.count) {
                PlayerCube(facelets: finished, turn: nil, arrow: nil, highlighted: [],
                           progress: Strings.solvedTitle)
            }
            Label { Text(saved ? Strings.solvedSaved : Strings.solvedNotsaved) } icon: {
                Image(systemName: saved ? "internaldrive" : "exclamationmark.triangle")
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(saved ? Tokens.Colors.textSecondary : Tokens.Colors.error)
            .accessibilityIdentifier("solved.saved")
            if let player {
                ShareLink(item: String(localized: Strings.solvedShareText(player.start, moves.count,
                                                                          moves.joined(separator: " ")))) {
                    Label { Text(Strings.solvedShare) } icon: { Image(systemName: "square.and.arrow.up") }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("solved.share")
            }
            Button { model.session.send(.done) } label: {
                Text(Strings.solvedNew).frame(maxWidth: .infinity, minHeight: 44)
            }
            .prominentButton()
            .accessibilityIdentifier("solved.new")
        }
        .padding(Tokens.Spacing.unit * 6)
        .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationBarBackButtonHidden()
        .onAppear {
            Feedback.play(.solved)
            // Under 1.5 s and never blocks input (TDD §3).
            withAnimation(reduceMotion ? nil : .spring(duration: 0.8, bounce: 0.5)) { celebrated = true }
        }
    }
}
