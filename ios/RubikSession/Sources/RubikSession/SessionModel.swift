// State, events and effects of the session controller (TDD §5.2), as defined by
// spec/session/session-spec.json version 6 (2 adds home.discard, 3 adds leave, 4 adds review.restored, 5 adds review.edit, 6 makes mismatch a re-entry). JSON field names follow the spec (snake_case), so
// the conformance vectors decode directly and a Kotlin port can share them.

/// Version of spec/session/session-spec.json this implementation follows.
public let sessionSpecVersion = 6

public enum Screen: String, Codable, Sendable {
    case home, entry, review, solving, player, solved
}

public struct Draft: Codable, Equatable, Sendable {
    public var facelets: String
    /// How the draft was entered: "editor", "notation", "scan", "demo".
    public var source: String

    public init(facelets: String, source: String) {
        self.facelets = facelets
        self.source = source
    }
}

public struct Validation: Codable, Equatable, Sendable {
    public var valid: Bool
    /// Failure kinds as core names ("parity", "color_count", …); empty when valid.
    public var failures: [String]

    public init(valid: Bool, failures: [String]) {
        self.valid = valid
        self.failures = failures
    }
}

public struct SolveRequestTag: Codable, Equatable, Sendable {
    public var requestID: Int
    public var revision: Int
    public var budgetMs: Int

    enum CodingKeys: String, CodingKey {
        case requestID = "request_id", revision, budgetMs = "budget_ms"
    }

    public init(requestID: Int, revision: Int, budgetMs: Int) {
        self.requestID = requestID
        self.revision = revision
        self.budgetMs = budgetMs
    }
}

public struct Playback: Codable, Equatable, Sendable {
    public var revision: Int
    /// The immutable state the solution was computed from; playback always starts here.
    public var start: String
    /// Moves in notation ("R", "U2", "F'").
    public var moves: [String]
    /// Number of committed moves.
    public var position: Int

    public init(revision: Int, start: String, moves: [String], position: Int) {
        self.revision = revision
        self.start = start
        self.moves = moves
        self.position = position
    }
}

public struct SessionState: Codable, Equatable, Sendable {
    public var screen: Screen = .home
    public var revision = 0
    public var draft: Draft?
    public var validation: Validation?
    public var solve: SolveRequestTag?
    public var nextRequestID = 1
    public var failure: String?
    public var player: Playback?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case screen, revision, draft, validation, solve, nextRequestID = "next_request_id", failure, player
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screen = try c.decode(Screen.self, forKey: .screen)
        revision = try c.decode(Int.self, forKey: .revision)
        draft = try c.decodeIfPresent(Draft.self, forKey: .draft)
        validation = try c.decodeIfPresent(Validation.self, forKey: .validation)
        solve = try c.decodeIfPresent(SolveRequestTag.self, forKey: .solve)
        nextRequestID = try c.decode(Int.self, forKey: .nextRequestID)
        failure = try c.decodeIfPresent(String.self, forKey: .failure)
        player = try c.decodeIfPresent(Playback.self, forKey: .player)
    }

    /// Writes every key, with null for absent values, as the spec's state does.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(screen, forKey: .screen)
        try c.encode(revision, forKey: .revision)
        try c.encode(draft, forKey: .draft)
        try c.encode(validation, forKey: .validation)
        try c.encode(solve, forKey: .solve)
        try c.encode(nextRequestID, forKey: .nextRequestID)
        try c.encode(failure, forKey: .failure)
        try c.encode(player, forKey: .player)
    }
}

public enum SessionEvent: Equatable, Sendable {
    case start(source: String, facelets: String)
    case resume
    case edit(facelets: String)
    case assembled
    case backToEntry
    case validated(revision: Int, valid: Bool, failures: [String])
    case confirm
    case retry
    case solveFinished(requestID: Int, revision: Int, outcome: String, moves: [String])
    case cancel
    case restored
    case stepForward
    case stepBack
    /// The user's cube differs from the expected state; re-enter it starting from `facelets`.
    case mismatch(facelets: String)
    case done
    case reset
    case leave
}

public enum SessionEffect: Equatable, Sendable {
    case validate(revision: Int, facelets: String)
    case startSolve(requestID: Int, revision: Int, facelets: String, budgetMs: Int)
    case cancelSolve(requestID: Int)
    case persistDraft
    case persistPlayer
    case saveRecord
    case clearDraft
}

// MARK: JSON, in the shape of the spec ({"type": "...", fields...})

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension SessionEvent: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func str(_ k: String) throws -> String { try c.decode(String.self, forKey: AnyKey(k)) }
        func int(_ k: String) throws -> Int { try c.decode(Int.self, forKey: AnyKey(k)) }
        func strings(_ k: String) throws -> [String] { try c.decode([String].self, forKey: AnyKey(k)) }
        switch try str("type") {
        case "start": self = .start(source: try str("source"), facelets: try str("facelets"))
        case "resume": self = .resume
        case "edit": self = .edit(facelets: try str("facelets"))
        case "assembled": self = .assembled
        case "back_to_entry": self = .backToEntry
        case "validated":
            self = .validated(revision: try int("revision"), valid: try c.decode(Bool.self, forKey: AnyKey("valid")),
                              failures: try strings("failures"))
        case "confirm": self = .confirm
        case "retry": self = .retry
        case "solve_finished":
            self = .solveFinished(requestID: try int("request_id"), revision: try int("revision"),
                                  outcome: try str("outcome"), moves: try strings("moves"))
        case "cancel": self = .cancel
        case "restored": self = .restored
        case "step_forward": self = .stepForward
        case "step_back": self = .stepBack
        case "mismatch": self = .mismatch(facelets: try str("facelets"))
        case "done": self = .done
        case "reset": self = .reset
        case "leave": self = .leave
        case let other:
            throw DecodingError.dataCorruptedError(forKey: AnyKey("type"), in: c,
                                                   debugDescription: "unknown event \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        func put<T: Encodable>(_ k: String, _ v: T) throws { try c.encode(v, forKey: AnyKey(k)) }
        switch self {
        case let .start(source, facelets): try put("type", "start"); try put("source", source); try put("facelets", facelets)
        case .resume: try put("type", "resume")
        case let .edit(facelets): try put("type", "edit"); try put("facelets", facelets)
        case .assembled: try put("type", "assembled")
        case .backToEntry: try put("type", "back_to_entry")
        case let .validated(revision, valid, failures):
            try put("type", "validated"); try put("revision", revision); try put("valid", valid); try put("failures", failures)
        case .confirm: try put("type", "confirm")
        case .retry: try put("type", "retry")
        case let .solveFinished(requestID, revision, outcome, moves):
            try put("type", "solve_finished"); try put("request_id", requestID); try put("revision", revision)
            try put("outcome", outcome); try put("moves", moves)
        case .cancel: try put("type", "cancel")
        case .restored: try put("type", "restored")
        case .stepForward: try put("type", "step_forward")
        case .stepBack: try put("type", "step_back")
        case let .mismatch(facelets): try put("type", "mismatch"); try put("facelets", facelets)
        case .done: try put("type", "done")
        case .reset: try put("type", "reset")
        case .leave: try put("type", "leave")
        }
    }
}

extension SessionEffect: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func str(_ k: String) throws -> String { try c.decode(String.self, forKey: AnyKey(k)) }
        func int(_ k: String) throws -> Int { try c.decode(Int.self, forKey: AnyKey(k)) }
        switch try str("type") {
        case "validate": self = .validate(revision: try int("revision"), facelets: try str("facelets"))
        case "start_solve":
            self = .startSolve(requestID: try int("request_id"), revision: try int("revision"),
                               facelets: try str("facelets"), budgetMs: try int("budget_ms"))
        case "cancel_solve": self = .cancelSolve(requestID: try int("request_id"))
        case "persist_draft": self = .persistDraft
        case "persist_player": self = .persistPlayer
        case "save_record": self = .saveRecord
        case "clear_draft": self = .clearDraft
        case let other:
            throw DecodingError.dataCorruptedError(forKey: AnyKey("type"), in: c,
                                                   debugDescription: "unknown effect \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        func put<T: Encodable>(_ k: String, _ v: T) throws { try c.encode(v, forKey: AnyKey(k)) }
        switch self {
        case let .validate(revision, facelets): try put("type", "validate"); try put("revision", revision); try put("facelets", facelets)
        case let .startSolve(requestID, revision, facelets, budgetMs):
            try put("type", "start_solve"); try put("request_id", requestID); try put("revision", revision)
            try put("facelets", facelets); try put("budget_ms", budgetMs)
        case let .cancelSolve(requestID): try put("type", "cancel_solve"); try put("request_id", requestID)
        case .persistDraft: try put("type", "persist_draft")
        case .persistPlayer: try put("type", "persist_player")
        case .saveRecord: try put("type", "save_record")
        case .clearDraft: try put("type", "clear_draft")
        }
    }
}
