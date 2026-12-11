import Foundation
import RubikPersistence
import Testing

@testable import RubikSolver

/// "R U F" from solved; the solution is "F' U' R'".
private let start = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

@Test func aRecordThatReplaysIsAccepted() {
    #expect(HistoryTransfer.isValid(SolveRecord(source: "editor", initialFacelets: start, moves: ["F'", "U'", "R'"])))
    #expect(HistoryTransfer.isValid(SolveRecord(source: "editor", initialFacelets: start, targetFacelets: start, moves: [])))
}

@Test func recordsThatDoNotReplayAreRejected() {
    // Wrong moves, unknown token, illegal start state, illegal target.
    #expect(!HistoryTransfer.isValid(SolveRecord(source: "editor", initialFacelets: start, moves: ["F'", "U'"])))
    #expect(!HistoryTransfer.isValid(SolveRecord(source: "editor", initialFacelets: start, moves: ["F'", "x", "R'"])))
    let illegal = "R" + FaceLetter.solvedFacelets.dropFirst()
    #expect(!HistoryTransfer.isValid(SolveRecord(source: "editor", initialFacelets: illegal, moves: [])))
    #expect(!HistoryTransfer.isValid(SolveRecord(source: "editor", initialFacelets: start, targetFacelets: illegal,
                                                 moves: ["F'", "U'", "R'"])))
}

@MainActor
@Test func importKeepsOnlyCheckedRecordsAndSkipsDuplicates() throws {
    let good = SolveRecord(source: "editor", initialFacelets: start, moves: ["F'", "U'", "R'"])
    let bad = SolveRecord(source: "editor", initialFacelets: start, moves: ["R"])
    let file = HistoryExport.json([good, bad])
    let store = try SolveStore(url: nil)
    #expect(try HistoryTransfer.importFile(file, into: store) == .init(added: 1, skipped: 1))
    #expect(try HistoryTransfer.importFile(file, into: store) == .init(added: 0, skipped: 2))
    #expect(try store.records().map(\.id) == [good.id])
    #expect(throws: HistoryExport.ImportError.notAnExport) { try HistoryTransfer.importFile(Data("{}".utf8), into: store) }
}

@Test func exportFilesAreWritten() throws {
    let files = try #require(HistoryTransfer.writeExports([SolveRecord(source: "demo", initialFacelets: start, moves: [])]))
    #expect(try HistoryExport.parse(Data(contentsOf: files.json)).count == 1)
    #expect(try String(contentsOf: files.csv, encoding: .utf8).hasPrefix("id,created_at_utc"))
}
