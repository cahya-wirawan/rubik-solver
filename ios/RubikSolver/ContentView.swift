import RubikCore
import SwiftUI

/// S0-05 bridge spike: sends facelets through the C interface and shows the structured
/// failures the core returns. Replaced by the real Solve screens in M1.
struct ContentView: View {
    /// Solved cube with the first U sticker painted R: ten R stickers, eight U.
    static let sample = "RUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

    @State private var facelets = ContentView.sample
    @State private var outcome: Outcome?

    var body: some View {
        NavigationStack {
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
                Section {
                    LabeledContent("Core API", value: RubikCore.apiVersion)
                    NavigationLink("Design tokens") { TokenPreviewView() }
                    NavigationLink("Renderer spike") { RendererSpikeView() }
                }
            }
            .navigationTitle("Bridge spike")
        }
        .onAppear(perform: validate)
    }

    private func validate() {
        outcome = Outcome(facelets: facelets)
    }
}

enum Outcome: Equatable {
    case failures([ValidationFailure])
    case passedImplementedChecks
    case error(String)

    init(facelets: String) {
        do {
            self = .failures(try RubikCore.validate(facelets))
        } catch RubikCoreError.notImplemented {
            self = .passedImplementedChecks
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
            Text("No failures found")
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
        case .passedImplementedChecks:
            Label("Step 1 passed. Piece, orientation and parity checks are not implemented yet.",
                  systemImage: "info.circle")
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
        case .edgeFlip: return "One edge is flipped"
        case .cornerTwist: return "One corner is twisted"
        case .parity: return "Two pieces are swapped"
        case .unrecognized(let raw): return "Unrecognized failure \(raw)"
        }
    }
}

#Preview {
    ContentView()
}
