import SwiftUI

/// Solved (TDD §2.3). S1-12 version: the badge, move count and New solve. S1-18 adds save
/// confirmation and sharing.
struct SolvedView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let moves = model.session.state.player?.moves.count ?? 0
        VStack(spacing: Tokens.Spacing.unit * 5) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(Tokens.Colors.success)
                .accessibilityHidden(true)
            Text(Strings.solvedTitle).font(.largeTitle.bold())
            Text(Strings.solvedMoves(moves)).foregroundStyle(Tokens.Colors.textSecondary)
            Button { model.session.send(.done) } label: {
                Text(Strings.solvedNew).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("solved.new")
        }
        .padding(Tokens.Spacing.unit * 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
