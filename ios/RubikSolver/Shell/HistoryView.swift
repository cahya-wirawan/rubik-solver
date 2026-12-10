import RubikPersistence
import SwiftUI

/// History (TDD §2.3): local records with source, date, method and move count; tap to replay,
/// swipe to delete. The empty state says solves stay on the device and offers the demo.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var records: [SolveRecord] = []

    var body: some View {
        NavigationStack {
            Group {
                if records.isEmpty {
                    ContentUnavailableView {
                        Label { Text(Strings.historyEmptyTitle) } icon: { Image(systemName: "clock.arrow.circlepath") }
                    } description: {
                        Text(Strings.historyEmptyBody)
                    } actions: {
                        Button { model.startDemo() } label: { Text(Strings.solveDemoTitle).frame(minHeight: 44) }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("history.demo")
                    }
                    .background(Tokens.Colors.surface)
                } else {
                    List {
                        ForEach(records) { record in
                            NavigationLink(value: record.id) { HistoryRow(record: record) }
                                .accessibilityIdentifier("history.row")
                        }
                        .onDelete { offsets in
                            for index in offsets { try? model.store?.deleteRecord(id: records[index].id) }
                        }
                    }
                }
            }
            .navigationTitle(Text(Strings.historyTitle))
            .navigationDestination(for: UUID.self) { id in
                if let record = records.first(where: { $0.id == id }) { ReplayView(record: record) }
            }
            .settingsInHeader()
        }
        .onAppear(perform: reload)
        .onChange(of: model.store?.recordsRevision) { reload() }
    }

    private func reload() {
        records = (try? model.store?.records()) ?? []
    }
}

private struct HistoryRow: View {
    let record: SolveRecord

    var body: some View {
        HStack(spacing: Tokens.Spacing.unit * 3) {
            CubeNetView(facelets: record.initialFacelets, stickerSize: 5, showGlyphs: false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Tokens.Spacing.unit) {
                Text(SourceName.of(record.source)).font(.headline)
                Text(record.createdAt, format: .dateTime.day().month().year().hour().minute())
                    .font(.footnote)
                    .foregroundStyle(Tokens.Colors.textSecondary)
                Text(MethodName.of(record.method))
                    .font(.footnote)
                    .foregroundStyle(Tokens.Colors.textSecondary)
            }
            Spacer(minLength: 0)
            Text(Strings.solveRecentMoves(record.moves.count))
                .font(.subheadline.monospacedDigit())
        }
        .padding(.vertical, Tokens.Spacing.unit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Strings.historyRow(
            String(localized: SourceName.of(record.source)),
            record.createdAt.formatted(date: .abbreviated, time: .shortened),
            String(localized: MethodName.of(record.method)),
            String(localized: Strings.solveRecentMoves(record.moves.count)))))
    }
}

enum MethodName {
    static func of(_ method: String) -> LocalizedStringResource {
        switch method {
        default: return Strings.methodKociemba
        }
    }
}

/// Replays a saved solve with the player's parts, independent of the session, so an
/// unfinished draft is never touched (TDD §2.3).
struct ReplayView: View {
    let record: SolveRecord
    @AppStorage(InstructionStyle.key) private var style: InstructionStyle = .sentences
    @State private var position = 0

    var body: some View {
        let facelets = CubeMath.state(from: record.initialFacelets, moves: record.moves, count: position)
            ?? record.initialFacelets
        let current = record.moves.indices.contains(position) ? MoveInstruction(record.moves[position]) : nil
        ScrollView {
            VStack(spacing: Tokens.Spacing.unit * 4) {
                GripReminder(start: record.initialFacelets, emphasized: false)
                CubeNetView(facelets: facelets, stickerSize: 20,
                            highlighted: current.map { PlayerView.positions(of: $0.face) } ?? [])
                    .accessibilityElement()
                    .accessibilityLabel(Text(Strings.replayTitle))
                if let current {
                    Text(Strings.playerProgress(position + 1, record.moves.count))
                        .font(.subheadline)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                    CurrentMove(instruction: current, style: style)
                } else {
                    Label { Text(Strings.replayFinished) } icon: { Image(systemName: "checkmark.seal.fill") }
                        .font(.title3.bold())
                        .foregroundStyle(Tokens.Colors.success)
                        .accessibilityIdentifier("replay.finished")
                }
                Scrubber(position: min(position, record.moves.count), count: record.moves.count + 1) { position = $0 }
                MoveList(moves: record.moves, position: position) { position = $0 }
                Transport(position: position,
                          back: { position = max(0, position - 1) },
                          forward: { position = min(record.moves.count, position + 1) })
                    .disabled(false)
            }
            .padding(Tokens.Spacing.unit * 4)
        }
        .navigationTitle(Text(Strings.replayTitle))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    HistoryView().environment(AppModel(arguments: ["-in-memory-store"]))
}
