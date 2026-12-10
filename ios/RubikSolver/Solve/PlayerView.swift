import RubikSession
import SwiftUI

/// The player (TDD §2.3, §8). S1-12 version: the cube at the current step, the move list, and
/// stepping. S1-17 adds sentences, grip reminder, scrubber, autoplay and screen wake.
struct PlayerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let session = model.session
        if let player = session.state.player {
            let facelets = CubeMath.state(from: player.start, moves: player.moves, count: player.position) ?? player.start
            ScrollView {
                VStack(spacing: Tokens.Spacing.unit * 5) {
                    CubeNetView(facelets: facelets, stickerSize: 20)
                    Text(progress(player))
                        .font(.headline)
                        .accessibilityIdentifier("player.progress")
                    if player.position < player.moves.count {
                        Text(player.moves[player.position])
                            .font(.system(.largeTitle, design: .monospaced).bold())
                            .accessibilityIdentifier("player.move")
                    }
                    MoveList(moves: player.moves, position: player.position)
                    HStack(spacing: Tokens.Spacing.unit * 4) {
                        Button { session.send(.stepBack) } label: {
                            Label { Text(Strings.playerPrevious) } icon: { Image(systemName: "backward.end.fill") }
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(player.position == 0)
                        .accessibilityIdentifier("player.previous")
                        Button { session.send(.stepForward) } label: {
                            Label { Text(Strings.playerNext) } icon: { Image(systemName: "forward.end.fill") }
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("player.next")
                    }
                }
                .padding(Tokens.Spacing.unit * 4)
            }
            .navigationTitle(Text(Strings.playerTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(Strings.playerClose) { session.send(.reset) }
                        .accessibilityIdentifier("player.close")
                }
            }
        }
    }

    private func progress(_ player: Playback) -> LocalizedStringResource {
        player.position == 0 ? Strings.playerStart : Strings.playerProgress(player.position, player.moves.count)
    }
}

/// The solution's moves with the current one highlighted (TDD §8).
struct MoveList: View {
    let moves: [String]
    let position: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Tokens.Spacing.unit * 2) {
                    ForEach(Array(moves.enumerated()), id: \.offset) { index, move in
                        Text(move)
                            .font(.body.monospaced())
                            .padding(.horizontal, Tokens.Spacing.unit * 2)
                            .padding(.vertical, Tokens.Spacing.unit)
                            .background(index == position ? Tokens.Colors.accent : Color.clear,
                                        in: RoundedRectangle(cornerRadius: Tokens.Radius.small))
                            .foregroundStyle(index == position ? Tokens.Colors.onAccent :
                                                index < position ? Tokens.Colors.textSecondary : Tokens.Colors.textPrimary)
                            .id(index)
                    }
                }
            }
            .onChange(of: position) { _, new in
                withAnimation { proxy.scrollTo(min(new, max(0, moves.count - 1)), anchor: .center) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(moves.joined(separator: " ")))
    }
}
