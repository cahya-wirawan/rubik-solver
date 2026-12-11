import RubikCore
import SwiftUI

/// Words for guided fixes and physical corrections (TDD §7.2). The core decides what the
/// edit is; this only names stickers and pieces by face, row, column and centre colour.
enum FixWording {
    /// "Top face, row 1, column 2" for a facelet index.
    static func location(_ index: Int) -> String {
        let face = FaceLetter.allCases.first { $0.index == index / 9 } ?? .u
        return String(localized: Strings.fixLocation(String(localized: face.faceName), (index % 9) / 3 + 1, index % 3 + 1))
    }

    static func colour(_ letter: Character) -> String {
        FaceLetter(rawValue: letter).map { String(localized: $0.colorName) } ?? "?"
    }

    static func text(for fix: GuidedFix, in facelets: String) -> String {
        let letters = Array(facelets)
        switch fix.kind {
        case let .recolor(position, color):
            return String(localized: Strings.fixRecolor(colour(letters[position]), location(position), colour(color)))
        case let .swap(a, b):
            return String(localized: Strings.fixSwap(colour(letters[a]), location(a), colour(letters[b]), location(b)))
        case let .rotateFace(face, turns):
            let name = FaceLetter(rawValue: face).map { String(localized: $0.faceName) } ?? "?"
            switch turns {
            case 1: return String(localized: Strings.fixRotateCw(name))
            case 2: return String(localized: Strings.fixRotateHalf(name))
            default: return String(localized: Strings.fixRotateCcw(name))
            }
        case .unrecognized:
            return ""
        }
    }

    /// Centre colours around a corner or edge position (TDD §6 position names).
    static let cornerFaces = ["URF", "UFL", "ULB", "UBR", "DFR", "DLF", "DBL", "DRB"]
    static let edgeFaces = ["UR", "UF", "UL", "UB", "DR", "DF", "DL", "DB", "FR", "FL", "BL", "BR"]

    private static func centres(_ name: String) -> [String] { name.map(colour) }

    static func text(for correction: PhysicalCorrection) -> String {
        switch correction.kind {
        case let .twistCorner(corner, clockwise):
            let c = centres(cornerFaces[corner])
            return String(localized: clockwise ? Strings.assistTwistCw(c[0], c[1], c[2]) : Strings.assistTwistCcw(c[0], c[1], c[2]))
        case let .flipEdge(edge):
            let c = centres(edgeFaces[edge])
            return String(localized: Strings.assistFlip(c[0], c[1]))
        case let .swapEdges(a, b):
            let first = centres(edgeFaces[a]), second = centres(edgeFaces[b])
            return String(localized: Strings.assistSwap(first[0], first[1], second[0], second[1]))
        case .unrecognized:
            return ""
        }
    }
}

/// The guided-fix suggestions under a failed review (TDD §7.2): each with its text, a before
/// and after preview of the faces it changes, and Apply, which is a normal edit.
struct GuidedFixList: View {
    let facelets: String
    let suggestions: FixSuggestions
    let apply: (GuidedFix) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 3) {
            Text(Strings.fixHeading).font(.headline).accessibilityAddTraits(.isHeader)
            if suggestions.isAmbiguous {
                Text(Strings.fixAmbiguous)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("fix.ambiguous")
            } else {
                Text(Strings.fixIntro)
                    .font(.subheadline)
                    .foregroundStyle(Tokens.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(suggestions.fixes.enumerated()), id: \.offset) { index, fix in
                    FixRow(facelets: facelets, fix: fix) { apply(fix) }
                        .accessibilityIdentifier("fix.row.\(index)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

private struct FixRow: View {
    let facelets: String
    let fix: GuidedFix
    let apply: () -> Void

    var body: some View {
        let text = FixWording.text(for: fix, in: facelets)
        VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            FixPreview(before: facelets, after: fix.facelets, changed: Set(fix.changed))
            Button(action: apply) {
                Text(Strings.fixApply).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(Text(Strings.fixApplyA11y(text)))
            .accessibilityIdentifier("fix.apply")
        }
        .padding(Tokens.Spacing.unit * 3)
        .background(Tokens.Colors.textPrimary.opacity(0.05), in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
        .accessibilityElement(children: .contain)
    }
}

/// Each face the fix touches, as entered and after the fix, with the changed stickers marked.
struct FixPreview: View {
    let before: String
    let after: String
    let changed: Set<Int>

    var body: some View {
        let faces = FaceLetter.allCases.filter { face in changed.contains { $0 / 9 == face.index } }
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Tokens.Spacing.unit * 4) { columns(faces) }
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) { columns(faces) }
        }
    }

    @ViewBuilder private func columns(_ faces: [FaceLetter]) -> some View {
        ForEach(faces) { face in
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                Text(face.faceName).font(.caption).foregroundStyle(Tokens.Colors.textSecondary)
                HStack(spacing: Tokens.Spacing.unit * 2) {
                    MiniFace(facelets: before, face: face, changed: changed, label: Strings.fixBefore)
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                    MiniFace(facelets: after, face: face, changed: changed, label: Strings.fixAfter)
                }
            }
        }
    }
}

private struct MiniFace: View {
    let facelets: String
    let face: FaceLetter
    let changed: Set<Int>
    let label: LocalizedStringResource
    private let size: CGFloat = 16

    var body: some View {
        let letters = facelets.stickers(of: face)
        Grid(horizontalSpacing: 1.5, verticalSpacing: 1.5) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        let i = row * 3 + column
                        StickerView(letter: letters[i], size: size)
                            .overlay {
                                if changed.contains(face.index * 9 + i) {
                                    RoundedRectangle(cornerRadius: size * Tokens.stickerCornerRatio)
                                        .strokeBorder(Tokens.Colors.accent, lineWidth: 2.5)
                                }
                            }
                    }
                }
            }
        }
        .padding(1.5)
        .background(Tokens.Colors.cubeBody, in: RoundedRectangle(cornerRadius: 5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(localized: label) + ", "
                                 + String(localized: Strings.cubeFaceA11y(String(localized: face.faceName),
                                                                          CubeNetView.colourList(letters)))))
    }
}

/// The unsolvable-cube assistant (TDD §7.2): physical corrections for a cube that was
/// twisted, flipped or reassembled, shown only after the user says the entry is right.
/// "I've corrected my cube" applies the corrected state as a normal edit.
struct UnsolvableAssistantView: View {
    let facelets: String
    let help: UnsolvableHelp
    let done: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 4) {
                    Text(Strings.assistIntro).fixedSize(horizontal: false, vertical: true)
                    CubeNetView(facelets: facelets, stickerSize: 18,
                                highlighted: Set(help.corrections.flatMap(\.positions)))
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("assist.net")
                    ForEach(Array(help.corrections.enumerated()), id: \.offset) { index, correction in
                        Label {
                            Text(FixWording.text(for: correction)).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "\(index + 1).circle.fill").foregroundStyle(Tokens.Colors.accent)
                        }
                        .accessibilityIdentifier("assist.step.\(index)")
                    }
                    Text(Strings.assistAny).font(.subheadline).foregroundStyle(Tokens.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(Strings.assistHow).font(.subheadline).foregroundStyle(Tokens.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Tokens.Spacing.unit * 4)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if let corrected = help.correctedFacelets { done(corrected) }
                    dismiss()
                } label: {
                    Text(Strings.assistDone).frame(maxWidth: .infinity, minHeight: 44)
                }
                .prominentButton()
                .padding(Tokens.Spacing.unit * 4)
                .background(.bar)
                .accessibilityIdentifier("assist.done")
            }
            .navigationTitle(Text(Strings.assistTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Strings.assistCancel) { dismiss() }.accessibilityIdentifier("assist.cancel")
                }
            }
        }
    }
}
