import SwiftUI
import Testing
import UIKit

@testable import RubikSolver

private func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> UInt32 {
    let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
    return UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
}

@Test func themeColoursResolvePerTheme() {
    // Values from spec/tokens/tokens.json.
    #expect(hex(Tokens.Colors.surface, .light) == 0xFAFAF8)
    #expect(hex(Tokens.Colors.surface, .dark) == 0x111114)
    #expect(hex(Tokens.Colors.accent, .light) == 0x5A3FD9)
    #expect(hex(Tokens.Colors.accent, .dark) == 0xB8A9FF)
    #expect(hex(Tokens.Colors.cubeRim, .dark) == 0x6E6E78)
}

@Test func stickerPaletteIsTheSameInBothThemes() {
    for sticker in Tokens.Sticker.allCases {
        #expect(hex(sticker.color, .light) == hex(sticker.color, .dark))
    }
    #expect(Tokens.Sticker.allCases.count == 6)
    #expect(hex(Tokens.Sticker.red.color, .light) == 0xD9303C)
}
