import SwiftUI

/// The cube as an unfolded net (TDD §2.3): U above F; L, F, R, B in a row; D below F. Each
/// face is one VoiceOver element that names its colours.
struct CubeNetView: View {
    let facelets: String
    var stickerSize: CGFloat = 18
    /// nil follows the glyph overlay setting.
    var showGlyphs: Bool?
    /// Facelet indices to mark, e.g. stickers named by a validation failure.
    var highlighted: Set<Int> = []
    /// Stickers the scan is unsure of (S3-09): a dashed ring and a question mark.
    var uncertain: Set<Int> = []
    /// VoiceOver hint when faces are buttons; nil uses the face editor's.
    var faceHint: LocalizedStringResource?
    /// Face drawn with a selection ring (face editor navigator).
    var selectedFace: FaceLetter?
    /// Makes each face a button (face editor navigator).
    var onSelectFace: ((FaceLetter) -> Void)?

    private var gap: CGFloat { max(1, stickerSize * 0.08) }
    private var faceSize: CGFloat { stickerSize * 3 + gap * 2 }
    private var faceGap: CGFloat { stickerSize * 0.25 }

    var body: some View {
        Grid(horizontalSpacing: faceGap, verticalSpacing: faceGap) {
            GridRow {
                Color.clear.frame(width: faceSize, height: faceSize)
                face(.u)
            }
            GridRow {
                face(.l)
                face(.f)
                face(.r)
                face(.b)
            }
            GridRow {
                Color.clear.frame(width: faceSize, height: faceSize)
                face(.d)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func face(_ face: FaceLetter) -> some View {
        let letters = facelets.stickers(of: face)
        return Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        let i = row * 3 + column
                        StickerView(letter: letters[i], size: stickerSize, showGlyph: showGlyphs)
                            .overlay {
                                if highlighted.contains(face.index * 9 + i) {
                                    RoundedRectangle(cornerRadius: stickerSize * Tokens.stickerCornerRatio)
                                        .strokeBorder(Tokens.Colors.error, lineWidth: max(2, stickerSize * 0.12))
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if uncertain.contains(face.index * 9 + i) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: stickerSize * Tokens.stickerCornerRatio)
                                            .strokeBorder(Tokens.Colors.accent,
                                                          style: StrokeStyle(lineWidth: max(2, stickerSize * 0.1), dash: [3, 2]))
                                        Image(systemName: "questionmark.circle.fill")
                                            .resizable()
                                            .frame(width: stickerSize * 0.45, height: stickerSize * 0.45)
                                            .foregroundStyle(Tokens.Colors.onAccent, Tokens.Colors.accent)
                                            .offset(x: stickerSize * 0.15, y: -stickerSize * 0.15)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                    }
                                }
                            }
                    }
                }
            }
        }
        .padding(gap)
        .background(Tokens.Colors.cubeBody, in: RoundedRectangle(cornerRadius: stickerSize * 0.3))
        .overlay {
            if selectedFace == face {
                RoundedRectangle(cornerRadius: stickerSize * 0.4)
                    .strokeBorder(Tokens.Colors.accent, lineWidth: 3)
                    .padding(-4)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onSelectFace?(face) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Strings.cubeFaceA11y(String(localized: face.faceName),
                                                     Self.colourList(letters) + uncertainNote(face))))
        .accessibilityAddTraits(onSelectFace == nil ? [] : (selectedFace == face ? [.isButton, .isSelected] : .isButton))
        .accessibilityHint(onSelectFace == nil ? Text(verbatim: "") : Text(faceHint ?? Strings.editorFaceSelect))
        .accessibilityAction { onSelectFace?(face) }
        .accessibilityIdentifier("net.face.\(face.rawValue)")
    }

    private func uncertainNote(_ face: FaceLetter) -> String {
        let count = (face.index * 9..<face.index * 9 + 9).filter(uncertain.contains).count
        return count == 0 ? "" : ", " + String(localized: Strings.netUncertainA11y(count))
    }

    static func colourList(_ letters: [Character]) -> String {
        letters.map { letter in
            FaceLetter(rawValue: letter).map { String(localized: $0.colorName) } ?? "?"
        }
        .formatted(.list(type: .and, width: .narrow))
    }
}

#Preview {
    CubeNetView(facelets: FaceLetter.solvedFacelets, stickerSize: 24)
        .padding()
}
