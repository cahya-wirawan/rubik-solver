import SwiftUI

/// The three-step coach shown the first time an entry flow opens (TDD §2.2). Skippable, and
/// shown again after Settings › Show entry tips again.
struct CoachOverlay: View {
    static let seenKey = "coach.entry.seen"
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @AppStorage(GlyphOverlay.key) private var glyphs = GlyphOverlay.defaultValue

    private let steps: [(LocalizedStringResource, LocalizedStringResource, String)] = [
        (Strings.coachOneTitle, Strings.coachOneBody, "cube"),
        (Strings.coachTwoTitle, Strings.coachTwoBody, "hand.raised"),
        (Strings.coachThreeTitle, Strings.coachThreeBody, "nosign"),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: Tokens.Spacing.unit * 6) {
                Spacer()
                Image(systemName: steps[step].2)
                    .font(.system(size: 56))
                    .foregroundStyle(Tokens.Colors.accent)
                    .accessibilityHidden(true)
                Text(steps[step].0).font(.title2.bold()).multilineTextAlignment(.center)
                Text(steps[step].1).multilineTextAlignment(.center)
                    .foregroundStyle(Tokens.Colors.textSecondary)
                if step == 0 {
                    HStack {
                        StickerView(letter: "U", size: 36, showGlyph: true)
                        StickerView(letter: "F", size: 36, showGlyph: true)
                    }
                    .accessibilityHidden(true)
                    // The glyph overlay is offered during first run (TDD §4).
                    Toggle(isOn: $glyphs) { Text(Strings.settingsGlyphs) }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("coach.glyphs")
                }
                Spacer()
                Text(verbatim: "\(step + 1) / \(steps.count)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Tokens.Colors.textSecondary)
                    .accessibilityHidden(true)
                Button {
                    if step + 1 < steps.count { step += 1 } else { dismiss() }
                } label: {
                    Text(step + 1 < steps.count ? Strings.coachNext : Strings.coachDone)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("coach.next")
            }
            .padding(Tokens.Spacing.unit * 6)
            .navigationTitle(Text(Strings.coachTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(Strings.coachSkip) { dismiss() }.accessibilityIdentifier("coach.skip")
                }
            }
        }
    }
}
