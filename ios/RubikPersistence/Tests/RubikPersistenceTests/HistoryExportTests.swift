import Foundation
import Testing

@testable import RubikPersistence

private let start = "UUUUUULLDFBBFRRFRRFFRFFRDDRRRUDDBDDBFFDLLDLLBLLLUBBUBB"

private func sample() -> [SolveRecord] {
    [SolveRecord(createdAt: Date(timeIntervalSince1970: 1_800_000_000.25), source: "editor", initialFacelets: start,
                 moves: ["F'", "U'", "R'"], computeTimeMs: 12),
     SolveRecord(createdAt: Date(timeIntervalSince1970: 1_800_000_100), source: "notation", initialFacelets: start,
                 targetFacelets: start, scramble: "R U F", moves: [], method: "kociemba", solveDurationMs: 61_000,
                 penalty: "+2")]
}

/// S2-07 "done when": an export imported into a clean store restores the history.
@MainActor
@Test func exportThenImportIntoAFreshStoreRestoresHistory() throws {
    let original = try SolveStore(url: nil)
    for record in sample() { try original.add(record) }
    let file = HistoryExport.json(try original.records())

    let fresh = try SolveStore(url: nil)
    #expect(try fresh.importRecords(try HistoryExport.parse(file)) == 2)
    #expect(try fresh.records() == original.records())
    // Importing the same file again adds nothing.
    #expect(try fresh.importRecords(try HistoryExport.parse(file)) == 0)
}

@Test func importRejectsWhatIsNotAnExport() {
    #expect(throws: HistoryExport.ImportError.notAnExport) { try HistoryExport.parse(Data("[]".utf8)) }
    #expect(throws: HistoryExport.ImportError.notAnExport) { try HistoryExport.parse(Data("not json".utf8)) }
    #expect(throws: HistoryExport.ImportError.notAnExport) {
        try HistoryExport.parse(Data(#"{"format":"other","version":1,"records":[]}"#.utf8))
    }
    #expect(throws: HistoryExport.ImportError.newerVersion(2)) {
        try HistoryExport.parse(Data(#"{"format":"rubik-solver-history","version":2,"records":[]}"#.utf8))
    }
    #expect(throws: HistoryExport.ImportError.tooLarge) {
        try HistoryExport.parse(Data(count: HistoryExport.maxBytes + 1))
    }
}

@Test func importRejectsMalformedRecords() throws {
    var document = try #require(try JSONSerialization.jsonObject(with: HistoryExport.json(sample())) as? [String: Any])
    var rows = try #require(document["records"] as? [[String: Any]])
    for (key, bad) in [("initial_facelets", "UUU" as Any), ("id", "nope"), ("facelets_format", 2),
                       ("solve_duration_ms", -5), ("created_at_utc", "yesterday"), ("extra", 1)] {
        var row = rows[1]
        row[key] = bad
        rows[1] = row
        document["records"] = rows
        let data = try JSONSerialization.data(withJSONObject: document)
        #expect(throws: HistoryExport.ImportError.badRecord(1), "\(key)") { try HistoryExport.parse(data) }
        rows = try #require((try JSONSerialization.jsonObject(with: HistoryExport.json(sample())) as? [String: Any])?["records"]
            as? [[String: Any]])
    }
}

@Test func csvQuotesAndDefusesFormulas() {
    #expect(HistoryExport.quoted("plain") == "plain")
    #expect(HistoryExport.quoted("a,b") == "\"a,b\"")
    #expect(HistoryExport.quoted("say \"hi\"") == "\"say \"\"hi\"\"\"")
    #expect(HistoryExport.quoted("=SUM(A1)") == "'=SUM(A1)")
    #expect(HistoryExport.quoted("+2") == "'+2")
    let lines = HistoryExport.csv(sample()).split(separator: "\r\n")
    #expect(lines.count == 3)
    #expect(lines[0].hasPrefix("id,created_at_utc,source,"))
    #expect(lines[1].contains("F' U' R'"))
}
