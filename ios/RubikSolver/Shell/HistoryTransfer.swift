import Foundation
import RubikCore
import RubikPersistence

/// History export and import in the app (TDD §9, S2-07). The file formats live in
/// `HistoryExport`; this adds the core's checks: an imported record is kept only if its
/// states are legal and its moves replay from the start to the target (solved if none).
enum HistoryTransfer {
    static func isValid(_ record: SolveRecord) -> Bool {
        guard (try? RubikCore.validate(record.initialFacelets))?.isEmpty == true else { return false }
        let target = record.targetFacelets ?? FaceLetter.solvedFacelets
        guard (try? RubikCore.validate(target))?.isEmpty == true,
              case .moves(let moves)? = try? RubikCore.parseMoves(record.moves.joined(separator: " ")),
              moves.count <= 25  // RUBIK_MAX_SOLUTION_MOVES
        else { return false }
        return (try? RubikCore.applyMoves(moves, to: record.initialFacelets)) == target
    }

    struct Outcome: Equatable {
        let added: Int
        let skipped: Int
    }

    /// Parses, checks and stores the records of an export file.
    @MainActor
    static func importFile(_ data: Data, into store: SolveStore) throws -> Outcome {
        let records = try HistoryExport.parse(data)
        let valid = records.filter(isValid)
        let added = try store.importRecords(valid)
        return Outcome(added: added, skipped: records.count - added)
    }

    /// Writes the export files to the temporary directory for sharing.
    /// Stands in for the export file while there is no history; the rows are disabled then.
    static let placeholder = FileManager.default.temporaryDirectory.appendingPathComponent("rubik-solver-history.json")

    static func writeExports(_ records: [SolveRecord]) -> (json: URL, csv: URL)? {
        let dir = FileManager.default.temporaryDirectory
        let json = dir.appendingPathComponent("rubik-solver-history.json")
        let csv = dir.appendingPathComponent("rubik-solver-history.csv")
        do {
            try HistoryExport.json(records).write(to: json, options: .atomic)
            try Data(HistoryExport.csv(records).utf8).write(to: csv, options: .atomic)
            return (json, csv)
        } catch {
            return nil
        }
    }
}
