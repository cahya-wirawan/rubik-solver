import RubikPersistence
import RubikSession
import SwiftUI

/// Solve home (TDD §2.2, §2.3): an orbiting cube, the demo action, a resume card for an
/// unfinished draft, and the last three solves. Entry actions are added with their screens
/// (S1-13 face editor, S1-14 notation, S3-07 scan).
struct SolveHomeView: View {
    @Environment(AppModel.self) private var model
    @State private var recent: [SolveRecord] = []

    var body: some View {
        let session = model.session
        ScrollView {
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 6) {
                OrbitingCubeView()
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                Text(Strings.solveIntro)
                    .font(.body)
                    .foregroundStyle(Tokens.Colors.textSecondary)

                if model.storageError != nil {
                    // TDD §9: solving never depends on storage; say so instead of failing.
                    VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                        Label { Text(Strings.homeStorageTitle).font(.headline) } icon: {
                            Image(systemName: "externaldrive.badge.exclamationmark")
                        }
                        .foregroundStyle(Tokens.Colors.error)
                        Text(Strings.homeStorageBody)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(Tokens.Spacing.unit * 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Tokens.Colors.error.opacity(0.08), in: RoundedRectangle(cornerRadius: Tokens.Radius.medium))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("home.storage")
                }

                if let draft = session.state.draft {
                    ResumeCard(draft: draft,
                               resume: { session.send(.resume) },
                               discard: { session.send(.reset) })
                }

                EntryActions(recentIsEmpty: recent.isEmpty, hasDraft: session.state.draft != nil,
                             scan: { model.startScan() },
                             enterColours: { session.send(.start(source: "editor", facelets: FaceEditing.blank)) },
                             typeScramble: {
                                 UserDefaults.standard.removeObject(forKey: NotationEntryView.textKey)
                                 session.send(.start(source: "notation", facelets: FaceLetter.solvedFacelets))
                             },
                             demo: { model.startDemo() })

                if !recent.isEmpty {
                    RecentSolves(records: recent)
                }
            }
            .padding(Tokens.Spacing.unit * 4)
        }
        .navigationTitle(Text(Strings.solveTitle))
        .settingsInHeader()
        .onAppear(perform: reload)
        .onChange(of: model.store?.recordsRevision) { reload() }
    }

    private func reload() {
        recent = Array(((try? model.store?.records()) ?? []).prefix(3))
    }
}

private struct EntryActions: View {
    let recentIsEmpty: Bool
    /// A start replaces the unfinished draft, so it is offered only when there is none.
    let hasDraft: Bool
    let scan: () -> Void
    let enterColours: () -> Void
    let typeScramble: () -> Void
    let demo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
            if !hasDraft {
                Button(action: scan) {
                    Label { Text(Strings.solveEntryScan) } icon: { Image(systemName: "camera.viewfinder") }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .prominentButton()
                .accessibilityIdentifier("solve.entry.scan")
                Button(action: enterColours) {
                    Label { Text(Strings.solveEntryEditor) } icon: { Image(systemName: "square.grid.3x3.fill") }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("solve.entry.editor")
                Button(action: typeScramble) {
                    Label { Text(Strings.solveEntryNotation) } icon: { Image(systemName: "keyboard") }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("solve.entry.notation")
            }
            Button(action: demo) {
                Label { Text(Strings.solveDemoTitle) } icon: { Image(systemName: "play.circle") }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .disabled(hasDraft)
            .accessibilityIdentifier("solve.demo")
            if recentIsEmpty {
                Text(Strings.solveDemoBody)
                    .font(.footnote)
                    .foregroundStyle(Tokens.Colors.textSecondary)
            }
        }
    }
}

private struct ResumeCard: View {
    let draft: Draft
    let resume: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 3) {
            Text(Strings.solveResumeTitle).font(.headline)
            HStack(alignment: .top, spacing: Tokens.Spacing.unit * 3) {
                CubeNetView(facelets: draft.facelets, stickerSize: 7, showGlyphs: false)
                    .accessibilityHidden(true)
                Text(SourceName.of(draft.source))
                    .font(.subheadline)
                    .foregroundStyle(Tokens.Colors.textSecondary)
            }
            HStack {
                Button(action: resume) { Text(Strings.solveResumeAction).frame(minHeight: 44) }
                    .prominentButton()
                    .accessibilityIdentifier("solve.resume")
                Button(role: .destructive, action: discard) { Text(Strings.solveResumeDiscard).frame(minHeight: 44) }
                    .accessibilityIdentifier("solve.discard")
            }
        }
        .padding(Tokens.Spacing.unit * 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Colors.textPrimary.opacity(0.05), in: RoundedRectangle(cornerRadius: Tokens.Radius.large))
    }
}

private struct RecentSolves: View {
    let records: [SolveRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 2) {
            Text(Strings.solveRecentTitle).font(.headline)
            ForEach(records) { record in
                HStack {
                    VStack(alignment: .leading) {
                        Text(SourceName.of(record.source))
                        Text(record.createdAt, format: .dateTime.day().month().hour().minute())
                            .font(.footnote)
                            .foregroundStyle(Tokens.Colors.textSecondary)
                    }
                    Spacer()
                    Text(Strings.solveRecentMoves(record.moves.count))
                        .foregroundStyle(Tokens.Colors.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .frame(minHeight: 44)
            }
        }
    }
}

/// How a cube was entered, for lists.
enum SourceName {
    static func of(_ source: String) -> LocalizedStringResource {
        switch source {
        case "editor": return Strings.sourceEditor
        case "notation": return Strings.sourceNotation
        case "scan": return Strings.sourceScan
        default: return Strings.sourceDemo
        }
    }
}

#Preview {
    NavigationStack { SolveHomeView() }
        .environment(AppModel(arguments: ["-in-memory-store"]))
}
