import RubikCore
import RubikSession
import SwiftUI

/// Notation entry (TDD §2.3): a text field with paste and a move keypad. Every change goes
/// through the core parser; a rejected token is underlined with its reason, and the preview
/// holds the state after the last valid prefix. Each valid change is a session edit.
struct NotationEntryView: View {
    /// The typed text survives leaving and resuming the draft.
    static let textKey = "notation.text"
    @Environment(AppModel.self) private var model
    @AppStorage(NotationEntryView.textKey) private var text = ""

    var body: some View {
        let session = model.session
        let reading = NotationReading(text)
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 4) {
                TextField(text: $text, prompt: Text(Strings.notationPlaceholder), axis: .vertical) {
                    Text(Strings.notationField)
                }
                .font(.title3.monospaced())
                .lineLimit(2...6)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(Tokens.Spacing.unit * 3)
                .background(Tokens.Colors.textPrimary.opacity(0.05), in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
                .accessibilityIdentifier("notation.field")

                HStack {
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { text = pasted }
                    }
                    .labelStyle(.titleAndIcon)
                    Button(Strings.notationClear, role: .destructive) { text = "" }
                        .disabled(text.isEmpty)
                        .accessibilityIdentifier("notation.clear")
                    Spacer()
                    Text(Strings.notationCount(reading.moveCount))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Tokens.Colors.textSecondary)
                        .accessibilityIdentifier("notation.count")
                }

                if let rejection = reading.rejection {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
                        Text(reading.marked).font(.body.monospaced())
                        Label { Text(Self.reason(rejection)) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                            .foregroundStyle(Tokens.Colors.error)
                            .accessibilityIdentifier("notation.reason")
                    }
                    .accessibilityElement(children: .combine)
                }

                MoveKeypad(text: $text)

                Text(reading.rejection == nil ? Strings.notationPreview : Strings.notationPreviewPrefix)
                    .font(.headline)
                CubeNetView(facelets: reading.facelets, stickerSize: 16)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("notation.preview")
            }
            .padding(Tokens.Spacing.unit * 4)
        }
        .safeAreaInset(edge: .bottom) {
            Button { session.send(.assembled) } label: {
                Text(Strings.editorDone).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(reading.rejection != nil || reading.moveCount == 0)
            .padding(Tokens.Spacing.unit * 4)
            .background(.bar)
            .accessibilityIdentifier("notation.done")
        }
        .navigationTitle(Text(Strings.notationTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(Strings.editorBack) { model.leaveEntry() }.accessibilityIdentifier("notation.close")
            }
        }
        .onChange(of: reading.facelets, initial: true) { _, facelets in
            if session.state.draft?.facelets != facelets { session.send(.edit(facelets: facelets)) }
        }
    }

    static func reason(_ r: NotationRejection) -> LocalizedStringResource {
        switch r.reason {
        case .unknownToken: return Strings.notationReasonUnknown(r.token)
        case .invalidTurn: return Strings.notationReasonTurn(r.token)
        case .wideMove: return Strings.notationReasonWide(r.token)
        case .sliceMove: return Strings.notationReasonSlice(r.token)
        case .rotation: return Strings.notationReasonRotation(r.token)
        case .tooManyTokens: return Strings.notationReasonToomany(r.token)
        case .unrecognized: return Strings.notationReasonOther(r.token)
        }
    }
}

/// What the core makes of the typed text: the moves, or the first rejected token; and the
/// cube state after the valid moves (the whole text, or the prefix before the rejection).
struct NotationReading {
    let moveCount: Int
    let rejection: NotationRejection?
    let facelets: String
    let marked: AttributedString

    init(_ text: String) {
        let solved = FaceLetter.solvedFacelets
        var marked = AttributedString(text)
        switch try? RubikCore.parseMoves(text) {
        case .moves(let moves)?:
            moveCount = moves.count
            rejection = nil
            facelets = (try? RubikCore.applyMoves(moves, to: solved)) ?? solved
        case .rejected(let r)?:
            rejection = r
            let prefix = r.validPrefix(of: text)
            if case .moves(let moves)? = try? RubikCore.parseMoves(prefix) {
                moveCount = moves.count
                facelets = (try? RubikCore.applyMoves(moves, to: solved)) ?? solved
            } else {
                moveCount = 0
                facelets = solved
            }
            let start = marked.index(marked.startIndex, offsetByCharacters: prefix.count)
            let end = marked.index(start, offsetByCharacters: min(r.token.count, marked.characters.count - prefix.count))
            marked[start..<end].underlineStyle = .single
            marked[start..<end].foregroundColor = Tokens.Colors.error
            marked[start..<end].font = .body.monospaced().bold()
        case nil:
            moveCount = 0
            rejection = nil
            facelets = solved
        }
        self.marked = marked
    }
}

/// Buttons for the 18 moves, a space and delete-last-move (TDD §2.3).
private struct MoveKeypad: View {
    @Binding var text: String

    var body: some View {
        VStack(spacing: Tokens.Spacing.unit * 2) {
            Grid(horizontalSpacing: Tokens.Spacing.unit * 2, verticalSpacing: Tokens.Spacing.unit * 2) {
                ForEach(["", "'", "2"], id: \.self) { suffix in
                    GridRow {
                        ForEach(FaceLetter.allCases) { face in
                            let move = String(face.rawValue) + suffix
                            Button { append(move) } label: {
                                Text(verbatim: move)
                                    .font(.body.monospaced().bold())
                                    .foregroundStyle(Tokens.Colors.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("keypad.\(move)")
                        }
                    }
                }
            }
            HStack(spacing: Tokens.Spacing.unit * 2) {
                Button { deleteLast() } label: {
                    Label { Text(Strings.notationKeypadDelete) } icon: { Image(systemName: "delete.left") }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(text.isEmpty)
                .accessibilityIdentifier("keypad.delete")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(Strings.notationKeypadA11y))
    }

    private func append(_ move: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = trimmed.isEmpty ? move : trimmed + " " + move
    }

    private func deleteLast() {
        var tokens = text.split(whereSeparator: \.isWhitespace)
        if !tokens.isEmpty { tokens.removeLast() }
        text = tokens.joined(separator: " ")
    }
}
