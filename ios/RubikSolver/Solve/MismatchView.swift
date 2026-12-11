import SwiftUI

/// "My cube doesn't match" (TDD §8, S2-08): the expected state at the current step as a net,
/// to compare with the cube in hand; step back to the last point that matches, or re-enter
/// the cube as it is now, which starts a new solve from there (session `mismatch`).
struct MismatchView: View {
    let expected: String
    let start: String
    let progress: LocalizedStringResource
    let canStepBack: Bool
    let stepBack: () -> Void
    let reenter: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let top = FaceLetter(rawValue: Array(start)[4]) ?? .u
        let front = FaceLetter(rawValue: Array(start)[22]) ?? .f
        NavigationStack {
            ScrollView {
                VStack(spacing: Tokens.Spacing.unit * 4) {
                    Text(Strings.mismatchIntro(String(localized: top.colorName), String(localized: front.colorName)))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(progress)
                        .font(.subheadline)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                        .accessibilityIdentifier("mismatch.progress")
                    CubeNetView(facelets: expected, stickerSize: 20)
                        .accessibilityIdentifier("mismatch.net")
                    Button(action: stepBack) {
                        Label { Text(Strings.mismatchBack) } icon: { Image(systemName: "backward.end.fill") }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canStepBack)
                    .accessibilityIdentifier("mismatch.back")
                    VStack(spacing: Tokens.Spacing.unit * 2) {
                        Button {
                            reenter()
                            dismiss()
                        } label: {
                            Text(Strings.mismatchReenter).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .prominentButton()
                        .accessibilityIdentifier("mismatch.reenter")
                        Text(Strings.mismatchReenterNote)
                            .font(.footnote)
                            .foregroundStyle(Tokens.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(Tokens.Spacing.unit * 4)
            }
            .navigationTitle(Text(Strings.mismatchTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Strings.mismatchMatches) { dismiss() }.accessibilityIdentifier("mismatch.matches")
                }
            }
        }
    }
}
