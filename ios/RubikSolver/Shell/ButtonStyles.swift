import SwiftUI

/// The primary action style: accent fill with `onAccent` text (TDD §3). SwiftUI's prominent
/// style always draws white text, which is about 2:1 on the light accent of the dark theme;
/// the token pair accent/onAccent is checked at 4.5:1 or more in both themes.
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? Tokens.Colors.onAccent : Tokens.Colors.textSecondary)
            .padding(.horizontal, Tokens.Spacing.unit * 4)
            .padding(.vertical, Tokens.Spacing.unit * 2)
            .background(isEnabled ? AnyShapeStyle(Tokens.Colors.accent) : AnyShapeStyle(Tokens.Colors.textSecondary.opacity(0.15)),
                        in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

extension View {
    func prominentButton() -> some View { buttonStyle(ProminentButtonStyle()) }
}
