import Foundation

/// History export and import files (TDD §9, S2-07). JSON is the exchange format: an export
/// can be imported again. CSV is for spreadsheets only. Neither contains device or user
/// identifiers; a record's `id` is the app-local UUID used to skip duplicates on import.
///
/// Imported files are untrusted: the size and record count are bounded, every field is typed
/// and length-checked, and unknown keys are rejected. Cube legality and move replay are
/// checked by the app with the core before records are stored.
public enum HistoryExport {
    public static let format = "rubik-solver-history"
    public static let version = 1
    public static let maxBytes = 5_000_000
    public static let maxRecords = 10_000

    public enum ImportError: Error, Equatable {
        case tooLarge
        case notAnExport
        case newerVersion(Int)
        case tooManyRecords
        /// A record at this index (0-based) is malformed.
        case badRecord(Int)
    }

    private static let recordKeys: Set<String> = [
        "id", "created_at_utc", "source", "facelets_format", "initial_facelets", "target_facelets",
        "scramble", "moves", "method", "solve_duration_ms", "penalty", "compute_time_ms",
    ]

    private static func iso() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }

    // MARK: Export

    public static func json(_ records: [SolveRecord], exportedAt: Date = Date()) -> Data {
        let dates = iso()
        let rows: [[String: Any]] = records.map { r in
            var row: [String: Any] = [
                "id": r.id.uuidString,
                "created_at_utc": dates.string(from: r.createdAt),
                "source": r.source,
                "facelets_format": r.faceletsFormat,
                "initial_facelets": r.initialFacelets,
                "moves": r.moves.joined(separator: " "),
                "method": r.method,
            ]
            row["target_facelets"] = r.targetFacelets
            row["scramble"] = r.scramble
            row["solve_duration_ms"] = r.solveDurationMs
            row["penalty"] = r.penalty
            row["compute_time_ms"] = r.computeTimeMs
            return row
        }
        let document: [String: Any] = [
            "format": format, "version": version,
            "exported_at_utc": dates.string(from: exportedAt), "records": rows,
        ]
        return (try? JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    public static func csv(_ records: [SolveRecord]) -> String {
        let dates = iso()
        let header = ["id", "created_at_utc", "source", "initial_facelets", "target_facelets", "scramble",
                      "moves", "move_count", "method", "solve_duration_ms", "penalty", "compute_time_ms"]
        let rows = records.map { r in
            [r.id.uuidString, dates.string(from: r.createdAt), r.source, r.initialFacelets, r.targetFacelets ?? "",
             r.scramble ?? "", r.moves.joined(separator: " "), String(r.moves.count), r.method,
             r.solveDurationMs.map(String.init) ?? "", r.penalty ?? "", r.computeTimeMs.map(String.init) ?? ""]
        }
        return ([header] + rows).map { $0.map(quoted).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// RFC 4180 quoting; a leading =, +, - or @ is prefixed with ' so spreadsheets do not run
    /// it as a formula.
    static func quoted(_ field: String) -> String {
        var value = field
        if let first = value.first, "=+-@".contains(first) { value = "'" + value }
        guard value.contains(where: { ",\"\r\n".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Import

    public static func parse(_ data: Data) throws -> [SolveRecord] {
        guard data.count <= maxBytes else { throw ImportError.tooLarge }
        guard let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              document["format"] as? String == format,
              let version = document["version"] as? Int,
              let rows = document["records"] as? [Any]
        else { throw ImportError.notAnExport }
        guard version <= Self.version else { throw ImportError.newerVersion(version) }
        guard rows.count <= maxRecords else { throw ImportError.tooManyRecords }
        let dates = iso()
        return try rows.enumerated().map { index, item in
            guard let row = item as? [String: Any], Set(row.keys).isSubset(of: recordKeys),
                  let record = record(row, dates: dates) else { throw ImportError.badRecord(index) }
            return record
        }
    }

    private static func record(_ row: [String: Any], dates: ISO8601DateFormatter) -> SolveRecord? {
        func text(_ key: String, max: Int) -> String?? {
            guard let value = row[key], !(value is NSNull) else { return .some(nil) }
            guard let s = value as? String, s.count <= max else { return nil }
            return .some(s)
        }
        func int(_ key: String) -> Int?? {
            guard let value = row[key], !(value is NSNull) else { return .some(nil) }
            guard let n = value as? Int, n >= 0, n < 1 << 40 else { return nil }
            return .some(n)
        }
        guard let idText = row["id"] as? String, let id = UUID(uuidString: idText),
              let created = (row["created_at_utc"] as? String).flatMap(dates.date(from:)),
              let source = row["source"] as? String, source.count <= 32,
              let format = row["facelets_format"] as? Int, format == 1,
              let initial = row["initial_facelets"] as? String, initial.count == 54,
              let moves = row["moves"] as? String, moves.count <= 400,
              let method = row["method"] as? String, method.count <= 32,
              case let .some(target) = text("target_facelets", max: 54), target == nil || target?.count == 54,
              case let .some(scramble) = text("scramble", max: 1000),
              case let .some(penalty) = text("penalty", max: 16),
              case let .some(duration) = int("solve_duration_ms"),
              case let .some(compute) = int("compute_time_ms")
        else { return nil }
        let tokens = moves.split(separator: " ").map(String.init)
        guard tokens.count <= 200 else { return nil }
        return SolveRecord(id: id, createdAt: created, source: source, faceletsFormat: format,
                           initialFacelets: initial, targetFacelets: target, scramble: scramble, moves: tokens,
                           method: method, solveDurationMs: duration, penalty: penalty, computeTimeMs: compute)
    }
}

extension SolveStore {
    /// Adds the records whose ID is not stored yet; returns how many were added.
    @discardableResult
    public func importRecords(_ incoming: [SolveRecord]) throws -> Int {
        var known = Set(try records().map(\.id))
        var added = 0
        for record in incoming where !known.contains(record.id) {
            try add(record)
            known.insert(record.id)
            added += 1
        }
        return added
    }
}
