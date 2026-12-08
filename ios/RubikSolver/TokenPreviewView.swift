import SwiftUI

/// S0-07: renders every design token so both themes can be checked by eye and in screenshots.
/// Everything on this screen comes from `Tokens` (generated from spec/tokens/tokens.json).
struct TokenPreviewView: View {
    private let unit = Tokens.Spacing.unit

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: unit * 6) {
                textSamples
                statusSamples
                stickerPalette
                radii
            }
            .padding(unit * 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Tokens.Colors.surface.ignoresSafeArea())
        .navigationTitle("Design tokens v\(Tokens.version)")
    }

    private var textSamples: some View {
        VStack(alignment: .leading, spacing: unit * 2) {
            Text("Text primary on surface")
                .foregroundStyle(Tokens.Colors.textPrimary)
                .font(.title3.weight(.semibold))
            Text("Text secondary on surface")
                .foregroundStyle(Tokens.Colors.textSecondary)
            Text("Accent text on surface")
                .foregroundStyle(Tokens.Colors.accent)
            Text("On accent")
                .foregroundStyle(Tokens.Colors.onAccent)
                .padding(.horizontal, unit * 4)
                .padding(.vertical, unit * 2)
                .background(Tokens.Colors.accent, in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
        }
    }

    private var statusSamples: some View {
        VStack(alignment: .leading, spacing: unit * 2) {
            Label("Error: always with an icon and text", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Tokens.Colors.error)
            Label("Success", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Tokens.Colors.success)
        }
    }

    private var stickerPalette: some View {
        VStack(alignment: .leading, spacing: unit * 2) {
            Text("Sticker palette on cube body")
                .foregroundStyle(Tokens.Colors.textSecondary)
                .font(.footnote)
            HStack(spacing: unit) {
                ForEach(Tokens.Sticker.allCases, id: \.self) { sticker in
                    StickerChip(sticker: sticker, edge: 48)
                }
            }
            .padding(unit * 2)
            .background(Tokens.Colors.cubeBody, in: RoundedRectangle(cornerRadius: Tokens.Radius.small))
            .overlay(
                RoundedRectangle(cornerRadius: Tokens.Radius.small)
                    .stroke(Tokens.Colors.cubeRim, lineWidth: 2)
            )
        }
    }

    private var radii: some View {
        HStack(spacing: unit * 3) {
            ForEach([Tokens.Radius.small, Tokens.Radius.medium, Tokens.Radius.large, Tokens.Radius.extraLarge],
                    id: \.self) { radius in
                RoundedRectangle(cornerRadius: radius)
                    .stroke(Tokens.Colors.textSecondary, lineWidth: 1)
                    .frame(width: 64, height: 64)
                    .overlay(Text("\(Int(radius))").foregroundStyle(Tokens.Colors.textSecondary).font(.footnote))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Corner radii 8, 12, 20 and 28 points")
    }
}

/// A sticker in the render palette with its colour name, so colour is never the only channel.
struct StickerChip: View {
    let sticker: Tokens.Sticker
    let edge: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: edge * Tokens.stickerCornerRatio)
            .fill(sticker.color)
            .frame(width: edge, height: edge)
            .overlay(
                Text(sticker.rawValue.prefix(1).uppercased())
                    .font(.headline)
                    .foregroundStyle(sticker.glyphColor)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sticker.rawValue)
    }
}

#Preview("Light") {
    NavigationStack { TokenPreviewView() }
}

#Preview("Dark") {
    NavigationStack { TokenPreviewView() }.preferredColorScheme(.dark)
}
