import RubikCore
import RubikSession
import SwiftUI

/// S1-10 developer screen: drives the session controller by hand and shows its state and the
/// transition log, so stale-result handling can be shown on a device (reset or cancel while
/// solving, then watch the late result logged as stale_result). Debug builds only; its strings
/// are deliberately not in the string file.
struct SessionSpikeView: View {
    @State private var runner = SessionRunner()
    @State private var scramble = "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2"

    var body: some View {
        Form {
            Section("Scramble") {
                TextField("Moves", text: $scramble, axis: .vertical)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
            }
            Section("Events") {
                button("start", .start(source: "notation", facelets: facelets()))
                button("resume", .resume)
                button("assembled", .assembled)
                button("back to entry", .backToEntry)
                button("confirm", .confirm)
                button("retry", .retry)
                button("cancel", .cancel)
                button("restored", .restored)
                button("step forward", .stepForward)
                button("step back", .stepBack)
                button("my cube doesn't match", .mismatch(facelets: "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"))
                button("done", .done)
                button("reset", .reset)
                button("leave", .leave)
            }
            Section("State") {
                LabeledContent("Screen", value: runner.state.screen.rawValue)
                LabeledContent("Revision", value: String(runner.state.revision))
                LabeledContent("Validation", value: runner.state.validation.map {
                    $0.valid ? "valid" : $0.failures.joined(separator: ", ")
                } ?? "–")
                LabeledContent("Solve request", value: runner.state.solve.map {
                    "#\($0.requestID) rev \($0.revision), \($0.budgetMs) ms"
                } ?? "–")
                LabeledContent("Failure", value: runner.state.failure ?? "–")
                if let player = runner.state.player {
                    Text("\(player.position)/\(player.moves.count): \(player.moves.joined(separator: " "))")
                        .font(.footnote.monospaced())
                }
            }
            Section("Transitions (newest first)") {
                ForEach(Array(runner.log.enumerated().reversed()), id: \.offset) { index, id in
                    Text("\(index + 1). \(id)")
                        .font(.footnote.monospaced())
                        .foregroundStyle(id == "stale_result" ? .orange : id == "ignored" ? .secondary : .primary)
                }
            }
        }
        .navigationTitle("Session controller")
    }

    private func button(_ title: String, _ event: SessionEvent) -> some View {
        Button(title) { runner.send(event) }
    }

    private func facelets() -> String {
        let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
        guard case .moves(let moves)? = try? RubikCore.parseMoves(scramble),
              let result = try? RubikCore.applyMoves(moves, to: solved) else { return solved }
        return result
    }
}

#Preview {
    NavigationStack { SessionSpikeView() }
}
