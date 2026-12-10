import Foundation
import Testing

@testable import RubikSession

// Runs the shared conformance vectors (spec/session/vectors.json) against the Swift controller
// and checks that every transition in spec/session/session-spec.json is exercised (S1-10).

private let specDir = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().appendingPathComponent("../../../../spec/session").standardized

private func json(_ name: String) throws -> [String: Any] {
    let data = try Data(contentsOf: specDir.appendingPathComponent(name))
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func decode<T: Decodable>(_ type: T.Type, _ object: Any) throws -> T {
    try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed))
}

private func object<T: Encodable>(_ value: T) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
}

private let fresh: [String: Any] = [
    "screen": "home", "revision": 0, "draft": NSNull(), "validation": NSNull(), "solve": NSNull(),
    "next_request_id": 1, "failure": NSNull(), "player": NSNull(),
]

/// Runs one vector; returns the transition IDs it exercised. Records an Issue per mismatch.
private func run(_ vector: [String: Any]) throws -> [String] {
    let name = vector["name"] as? String ?? "?"
    var initial = fresh
    for (k, v) in vector["initial"] as? [String: Any] ?? [:] { initial[k] = v }
    var state = try decode(SessionState.self, initial)
    var seen: [String] = []
    for (i, raw) in (vector["steps"] as? [[String: Any]] ?? []).enumerated() {
        let event = try decode(SessionEvent.self, try #require(raw["event"]))
        let step = SessionController.reduce(state, event)
        let at = "\(name), step \(i + 1) (\(event))"
        #expect(step.transition == raw["transition"] as? String, "\(at): transition")
        let effects = try decode([SessionEffect].self, raw["effects"] ?? [])
        #expect(step.effects == effects, "\(at): effects")
        if raw["unchanged"] as? Bool == true {
            #expect(step.state == state, "\(at): state should be unchanged")
        }
        let actual = try object(step.state)
        for (key, expected) in raw["state"] as? [String: Any] ?? [:] {
            #expect(actual.keys.contains(key), "\(at): unknown state key \(key)")
            let same = (actual[key] as? NSObject)?.isEqual(expected) ?? false
            #expect(same, "\(at): \(key) is \(actual[key] ?? "nil"), expected \(expected)")
        }
        seen.append(step.transition)
        state = step.state
    }
    return seen
}

@Test func vectorsMatchTheSpecVersion() throws {
    let spec = try json("session-spec.json")
    let vectors = try json("vectors.json")
    #expect(spec["version"] as? Int == sessionSpecVersion)
    #expect(vectors["spec_version"] as? Int == sessionSpecVersion)
}

@Test func conformanceVectors() throws {
    let vectors = try #require(try json("vectors.json")["vectors"] as? [[String: Any]])
    #expect(vectors.count >= 8)
    for vector in vectors { _ = try run(vector) }
}

@Test func everySpecTransitionIsCoveredByAVector() throws {
    let spec = try #require(try json("session-spec.json")["transitions"] as? [[String: Any]])
    let ids = Set(spec.compactMap { $0["id"] as? String })
    var covered = Set<String>()
    for vector in try #require(try json("vectors.json")["vectors"] as? [[String: Any]]) {
        covered.formUnion(try run(vector))
    }
    #expect(ids.subtracting(covered).isEmpty, "uncovered transitions: \(ids.subtracting(covered).sorted())")
    #expect(covered.subtracting(ids).isEmpty, "transitions not in the spec: \(covered.subtracting(ids).sorted())")
}

@Test func stateRoundTripsThroughJSON() throws {
    var state = SessionState()
    state.screen = .player
    state.draft = Draft(facelets: "A", source: "editor")
    state.player = Playback(revision: 1, start: "A", moves: ["R"], position: 1)
    let data = try JSONEncoder().encode(state)
    #expect(try JSONDecoder().decode(SessionState.self, from: data) == state)
    #expect(String(decoding: data, as: UTF8.self).contains("\"solve\":null"))
}
