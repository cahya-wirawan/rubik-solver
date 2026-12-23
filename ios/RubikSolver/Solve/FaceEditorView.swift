import RubikSession
import SwiftUI

/// Face editor (TDD §2.3): one large face at a time, a palette with counts, and the mini net
/// as navigator. Every change is a session `edit`, so it is persisted and invalidates any
/// earlier validation. Done is enabled once all 54 stickers are set.
struct FaceEditorView: View {
    @Environment(AppModel.self) private var model
    @State private var face: FaceLetter = .f
    @State private var colour: FaceLetter = .u
    /// Compact height is a phone in landscape: navigator beside the face (TDD §3.5).
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let session = model.session
        let facelets = session.state.draft?.facelets ?? FaceEditing.blank
        let unset = FaceEditing.unsetCount(facelets)
        let wide = verticalSizeClass == .compact
        // One layout switched in place, so the selected face and colour survive rotation.
        let layout = wide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: Tokens.Spacing.unit * 6))
            : AnyLayout(VStackLayout(spacing: Tokens.Spacing.unit * 5))
        ScrollView {
            layout {
                VStack(spacing: Tokens.Spacing.unit * 5) {
                    CubeNetView(facelets: facelets, stickerSize: 11, showGlyphs: false,
                                selectedFace: face, onSelectFace: { face = $0 })
                        .accessibilityIdentifier("editor.net")

                    VStack(spacing: Tokens.Spacing.unit * 2) {
                        Text(face.faceName).font(.title2.bold())
                        Text(hint(for: face))
                            .font(.footnote)
                            .foregroundStyle(Tokens.Colors.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: wide ? .infinity : nil)

                VStack(spacing: Tokens.Spacing.unit * 5) {
                    LargeFace(face: face, facelets: facelets, colour: colour, size: wide ? 60 : 76) { index in
                        session.send(.edit(facelets: FaceEditing.setting(facelets, at: index, to: colour.rawValue)))
                    }

                    Palette(counts: FaceEditing.counts(facelets), selection: $colour)

                    HStack(spacing: Tokens.Spacing.unit * 3) {
                        Button {
                            session.send(.edit(facelets: FaceEditing.rotatingClockwise(facelets, face: face)))
                        } label: {
                            Label { Text(Strings.editorRotate) } icon: { Image(systemName: "rotate.right") }
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("editor.rotate")
                        Button(role: .destructive) {
                            session.send(.edit(facelets: FaceEditing.clearing(facelets, face: face)))
                        } label: {
                            Label { Text(Strings.editorClear) } icon: { Image(systemName: "eraser") }
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("editor.clear")
                    }
                    .buttonStyle(.bordered)

                    Text(Strings.editorRemaining(unset))
                        .font(.footnote)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                        .opacity(unset == 0 ? 0 : 1)
                }
                .frame(maxWidth: wide ? .infinity : nil)
            }
            .padding(Tokens.Spacing.unit * 4)
        }
        .safeAreaInset(edge: .bottom) {
            Button { session.send(.assembled) } label: {
                Text(Strings.editorDone).frame(maxWidth: .infinity, minHeight: 44)
            }
            .prominentButton()
            .disabled(unset > 0)
            .padding(Tokens.Spacing.unit * 4)
            .background(.bar)
            .accessibilityIdentifier("editor.done")
        }
        .navigationTitle(Text(Strings.editorTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                // The draft stays stored; Solve home offers to continue it.
                Button(Strings.editorBack) { model.leaveEntry() }
                    .accessibilityIdentifier("editor.close")
            }
        }
    }

    private func hint(for face: FaceLetter) -> LocalizedStringResource {
        switch face {
        case .u: return Strings.editorHintU
        case .d: return Strings.editorHintD
        default: return Strings.editorHintSide
        }
    }
}

/// The current face as a 3×3 grid of large stickers. Rows are VoiceOver containers, so the
/// grid is navigable by row and column (TDD §4). Also used by the scan recorder (Debug).
struct LargeFace: View {
    let face: FaceLetter
    let facelets: String
    let colour: FaceLetter
    var size: CGFloat = 76
    let set: (Int) -> Void

    var body: some View {
        let letters = facelets.stickers(of: face)
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        sticker(letters, row: row, column: column)
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .padding(8)
        .background(Tokens.Colors.cubeBody, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func sticker(_ letters: [Character], row: Int, column: Int) -> some View {
        let i = row * 3 + column
        let index = face.index * 9 + i
        let letter = letters[i]
        let colourName = FaceLetter(rawValue: letter).map { String(localized: $0.colorName) }
            ?? String(localized: Strings.editorStickerEmpty)
        let label = Text(Strings.editorStickerA11y(String(localized: face.faceName), row + 1, column + 1, colourName))
        if FaceEditing.isCenter(i) {
            StickerView(letter: letter, size: size)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityHint(Text(Strings.editorStickerCenter))
        } else {
            Button { set(index) } label: {
                StickerView(letter: letter, size: size)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityHint(Text(Strings.editorStickerHint(String(localized: colour.colorName))))
            .accessibilityIdentifier("editor.sticker.\(index)")
        }
    }
}

/// The six colours with glyph, name and count (TDD §2.3, §4). A count above nine is flagged
/// as soon as it happens, before full validation. Also used by the scan recorder (Debug).
struct Palette: View {
    let counts: [FaceLetter: Int]
    @Binding var selection: FaceLetter

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Tokens.Spacing.unit * 2)],
                  spacing: Tokens.Spacing.unit * 2) {
            ForEach(FaceLetter.allCases) { letter in
                chip(letter)
            }
        }
    }

    private func chip(_ letter: FaceLetter) -> some View {
        let count = counts[letter] ?? 0
        let selected = selection == letter
        return Button { selection = letter } label: {
            HStack(spacing: Tokens.Spacing.unit * 2) {
                StickerView(letter: letter.rawValue, size: 26, showGlyph: true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(letter.colorName).font(.subheadline.weight(.semibold))
                    if count > 9 {
                        Text(Strings.editorPaletteOver).font(.caption2.bold()).foregroundStyle(Tokens.Colors.error)
                    }
                    Text(verbatim: "\(count)/9")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(count > 9 ? Tokens.Colors.error : Tokens.Colors.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(Tokens.Spacing.unit * 2)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(selected ? Tokens.Colors.accent.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
            .overlay {
                RoundedRectangle(cornerRadius: Tokens.Radius.medium)
                    .strokeBorder(count > 9 ? Tokens.Colors.error : selected ? Tokens.Colors.accent : Tokens.Colors.textSecondary.opacity(0.3),
                                  lineWidth: selected || count > 9 ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(Strings.editorPaletteA11y(String(localized: letter.colorName), count)))
        .accessibilityValue(count > 9 ? Text(Strings.editorPaletteOver) : Text(verbatim: ""))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("editor.palette.\(letter.rawValue)")
    }
}
