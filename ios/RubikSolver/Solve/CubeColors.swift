import SwiftUI

/// Face letters (TDD §6) to render colours, names and glyphs. The default colour scheme for
/// flows without a physical cube: U white, F green, R red, B blue, L orange, D yellow. Colour
/// is never the only channel: every sticker can carry a glyph, and VoiceOver reads names.
enum FaceLetter: Character, CaseIterable, Identifiable {
    case u = "U", r = "R", f = "F", d = "D", l = "L", b = "B"

    var id: Character { rawValue }

    static let solvedFacelets = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

    var sticker: Tokens.Sticker {
        switch self {
        case .u: return .white
        case .r: return .red
        case .f: return .green
        case .d: return .yellow
        case .l: return .orange
        case .b: return .blue
        }
    }

    /// Glyph drawn on the sticker (SF Symbol), distinct by shape.
    var glyph: String {
        switch self {
        case .u: return "circle.fill"
        case .r: return "diamond.fill"
        case .f: return "plus"
        case .d: return "triangle.fill"
        case .l: return "square.fill"
        case .b: return "star.fill"
        }
    }

    var colorName: LocalizedStringResource {
        switch sticker {
        case .white: return Strings.colorWhite
        case .yellow: return Strings.colorYellow
        case .red: return Strings.colorRed
        case .orange: return Strings.colorOrange
        case .blue: return Strings.colorBlue
        case .green: return Strings.colorGreen
        }
    }

    var faceName: LocalizedStringResource {
        switch self {
        case .u: return Strings.faceU
        case .r: return Strings.faceR
        case .f: return Strings.faceF
        case .d: return Strings.faceD
        case .l: return Strings.faceL
        case .b: return Strings.faceB
        }
    }

    /// Position of the face in the facelet string (URFDLB).
    var index: Int { FaceLetter.allCases.firstIndex(of: self)! }
}

/// One sticker; an unknown letter draws as an empty, outlined square.
struct StickerView: View {
    let letter: Character
    let size: CGFloat
    /// nil follows the glyph overlay setting; palette chips and the grip reminder pass true.
    var showGlyph: Bool?
    @AppStorage(GlyphOverlay.key) private var overlay = GlyphOverlay.defaultValue

    var body: some View {
        let showGlyph = GlyphOverlay.shows(explicit: self.showGlyph, setting: overlay)
        let face = FaceLetter(rawValue: letter)
        RoundedRectangle(cornerRadius: size * Tokens.stickerCornerRatio)
            .fill(face?.sticker.color ?? Color.clear)
            .overlay {
                if face == nil {
                    RoundedRectangle(cornerRadius: size * Tokens.stickerCornerRatio)
                        .strokeBorder(Tokens.Colors.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
                }
            }
            .overlay {
                if showGlyph, let face {
                    Image(systemName: face.glyph)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size * 0.32, height: size * 0.32)
                        .foregroundStyle(face.sticker.glyphColor)
                }
            }
            .frame(width: size, height: size)
            // An unset sticker has a clear fill, which is not hit-testable on its own.
            .contentShape(RoundedRectangle(cornerRadius: size * Tokens.stickerCornerRatio))
    }
}

extension String {
    /// The nine letters of `face`; padded with "?" if the string is short.
    func stickers(of face: FaceLetter) -> [Character] {
        let chars = Array(self)
        return (0..<9).map { i in
            let index = face.index * 9 + i
            return index < chars.count ? chars[index] : "?"
        }
    }
}

/// The glyph overlay setting (TDD §4): a symbol on every sticker, on by default. Palette chips,
/// the grip reminder and the coach always show glyphs, since they also name colours.
enum GlyphOverlay {
    static let key = "glyphs.overlay"
    static let defaultValue = true

    static func shows(explicit: Bool?, setting: Bool) -> Bool { explicit ?? setting }
}
