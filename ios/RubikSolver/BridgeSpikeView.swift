import RubikCore
import SwiftUI

/// S0-05 bridge spike: sends facelets through the C interface and shows the structured
/// failures the core returns. Since S1-08 it also scrambles with notation and solves the
/// result asynchronously, so the core operations can be shown on a device. Developer tool,
/// reachable from Settings in debug builds only; its strings are deliberately not in the
/// string file.
struct BridgeSpikeView: View {
    /// Solved cube with the first U sticker painted R: ten R stickers, eight U.
    static let sample = "RUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

    @State private var facelets = BridgeSpikeView.sample
    @State private var outcome: Outcome?
    @State private var scramble = "R U2 F' L D B2 R' U F2 D' L2 B U' R2 F D L'"
    @State private var solveReport: String?
    @State private var solveTask: Task<Void, Never>?

    var body: some View {
        Form {
            Section("Facelets (URFDLB)") {
                TextField("54 face letters", text: $facelets, axis: .vertical)
                    .font(.body.monospaced())
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("facelets")
                Button("Validate", action: validate)
                    .accessibilityIdentifier("validate")
            }
            if let outcome {
                Section("Core result") {
                    OutcomeView(outcome: outcome)
                }
            }
            Section("Scramble and solve") {
                TextField("Moves", text: $scramble, axis: .vertical)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("scramble")
                if solveTask == nil {
                    Button("Scramble and solve", action: scrambleAndSolve)
                        .accessibilityIdentifier("solve")
                } else {
                    Button("Cancel", role: .cancel) { solveTask?.cancel() }
                }
                if let solveReport {
                    Text(solveReport)
                        .font(.footnote.monospaced())
                        .accessibilityIdentifier("solveReport")
                }
            }
            Section {
                LabeledContent("Core API", value: RubikCore.apiVersion)
            }
        }
        .navigationTitle("Bridge spike")
        .onAppear(perform: validate)
    }

    private func validate() {
        outcome = Outcome(facelets: facelets)
    }

    private func scrambleAndSolve() {
        let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
        do {
            switch try RubikCore.parseMoves(scramble) {
            case .rejected(let r):
                solveReport = "Rejected token \(r.tokenIndex + 1) \"\(r.token)\": \(r.reason)"
                return
            case .moves(let moves):
                facelets = try RubikCore.applyMoves(moves, to: solved)
                validate()
            }
        } catch {
            solveReport = "Core error: \(error)"
            return
        }
        let start = facelets
        solveReport = "Solving…"
        solveTask = Task {
            let began = ContinuousClock.now
            do {
                let result = try await RubikCore.solve(start)
                let elapsed = ContinuousClock.now - began
                let moves = result.moves.map(\.description).joined(separator: " ")
                let replayed = result.outcome == .ok ? try RubikCore.applyMoves(result.moves, to: start) == solved : false
                solveReport = "\(result.outcome) in \(elapsed.formatted(.units(allowed: [.milliseconds])))\n" +
                    "\(result.moves.count) moves: \(moves)\nreplays to solved: \(replayed)"
            } catch {
                solveReport = "Core error: \(error)"
            }
            solveTask = nil
        }
    }
}

enum Outcome: Equatable {
    case failures([ValidationFailure])
    case error(String)

    init(facelets: String) {
        do {
            self = .failures(try RubikCore.validate(facelets))
        } catch {
            self = .error(String(describing: error))
        }
    }
}

private struct OutcomeView: View {
    let outcome: Outcome

    var body: some View {
        switch outcome {
        case .failures(let failures) where failures.isEmpty:
            Label("Valid cube state", systemImage: "checkmark.circle")
        case .failures(let failures):
            ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                VStack(alignment: .leading, spacing: 4) {
                    Label(failure.summary, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    if !failure.positions.isEmpty {
                        Text("Positions: " + failure.positions.map(String.init).joined(separator: ", "))
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        case .error(let message):
            Label("Core error: \(message)", systemImage: "xmark.octagon")
                .foregroundStyle(.red)
        }
    }
}

extension ValidationFailure {
    /// Spike wording only. Real copy comes from the string file (TDD §2.4) in S1-15.
    var summary: String {
        let face = symbol.map(String.init) ?? "?"
        switch kind {
        case .wrongLength: return "Expected 54 stickers, got \(count)"
        case .unknownSticker: return "Unknown sticker letters"
        case .wrongCenter: return "Centre should be \(face)"
        case .colorCount: return "\(face) appears \(count) times, expected 9"
        case .unknownPiece: return "A piece that does not exist"
        case .duplicatePiece: return "A piece appears twice"
        case .edgeFlip: return "Edge flips do not add up (one edge flipped)"
        case .cornerTwist: return "Corner twists do not add up (one corner twisted)"
        case .parity: return "Two pieces are swapped"
        case .unrecognized(let raw): return "Unrecognized failure \(raw)"
        }
    }
}

#Preview {
    NavigationStack { BridgeSpikeView() }
}
