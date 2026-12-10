import CoreData
import Foundation
import RubikSession
import Testing

@testable import RubikPersistence

// S1-11: records and draft round-trip, and a store written with schema 1 migrates to a dummy
// schema 2 with its data intact.

private func tempURL() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rubik-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("Solves.sqlite")
}

/// A dummy next schema: version 1 plus an optional SolveRecord.notes and a Tag entity.
private let dummyV2: NSManagedObjectModel = {
    let model = NSManagedObjectModel()
    model.versionIdentifiers = ["2"]
    let tag = NSEntityDescription()
    tag.name = "Tag"
    tag.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
    tag.properties = [PersistenceSchema.attribute("name", .stringAttributeType)]
    model.entities = [
        PersistenceSchema.solveRecordEntity(extra: [PersistenceSchema.attribute("notes", .stringAttributeType, optional: true)]),
        PersistenceSchema.draftEntity(),
        tag,
    ]
    return model
}()

private func withDummyV2(_ version: Int) -> NSManagedObjectModel? {
    version == 2 ? dummyV2 : PersistenceSchema.model(version: version)
}

private func sample(_ n: Int) -> SolveRecord {
    SolveRecord(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")!,
                createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(n)), source: "editor",
                initialFacelets: "F\(n)", scramble: n == 0 ? "R U" : nil, moves: ["R", "U'", "F2"],
                solveDurationMs: n == 1 ? 12_345 : nil, penalty: n == 1 ? "+2" : nil, computeTimeMs: 3)
}

private func draftState() -> SessionState {
    var state = SessionState()
    state.screen = .player
    state.revision = 4
    state.draft = Draft(facelets: "X", source: "notation")
    state.player = Playback(revision: 4, start: "X", moves: ["R", "U"], position: 1)
    return state
}

@MainActor
@Test func recordsRoundTripNewestFirst() throws {
    let store = try SolveStore(url: nil)
    try store.add(sample(0))
    try store.add(sample(1))
    let records = try store.records()
    #expect(records == [sample(1), sample(0)])
    try store.deleteRecord(id: records[0].id)
    #expect(try store.records().map(\.initialFacelets) == ["F0"])
}

@MainActor
@Test func draftRoundTripsAndClears() throws {
    let store = try SolveStore(url: nil)
    #expect(try store.loadDraft() == nil)
    store.persistDraft(draftState())
    var later = draftState()
    later.player?.position = 2
    store.persistPlayer(later)
    #expect(try store.loadDraft() == later)
    store.clearDraft()
    #expect(try store.loadDraft() == nil)
    #expect(store.lastError == nil)
}

@MainActor
@Test func saveRecordFromTheSessionState() throws {
    let store = try SolveStore(url: nil)
    store.saveRecord(draftState())
    let record = try #require(try store.records().first)
    #expect(record.initialFacelets == "X")
    #expect(record.moves == ["R", "U"])
    #expect(record.source == "notation")
    #expect(record.method == "kociemba")
}

@MainActor
@Test func deleteAllRemovesRecordsAndDraft() throws {
    let store = try SolveStore(url: nil)
    try store.add(sample(0))
    store.persistDraft(draftState())
    try store.deleteAll()
    #expect(try store.records().isEmpty)
    #expect(try store.loadDraft() == nil)
}

@MainActor
@Test func dataSurvivesReopening() throws {
    let url = try tempURL()
    do {
        let store = try SolveStore(url: url)
        try store.add(sample(0))
        store.persistDraft(draftState())
    }
    let reopened = try SolveStore(url: url)
    #expect(try reopened.records().map(\.initialFacelets) == ["F0"])
    #expect(try reopened.loadDraft() == draftState())
    #expect(try SolveStore.storedVersion(at: url) == 1)
}

@MainActor
@Test func migratesSchema1ToADummySchema2() throws {
    let url = try tempURL()
    do {
        let v1 = try SolveStore(url: url)
        try v1.add(sample(0))
        try v1.add(sample(1))
        v1.persistDraft(draftState())
    }
    let v2 = try SolveStore(url: url, version: 2, model: withDummyV2)
    #expect(try SolveStore.storedVersion(at: url) == 2)
    #expect(try v2.records().map(\.initialFacelets) == ["F1", "F0"])
    #expect(try v2.records().first?.penalty == "+2")
    #expect(try v2.loadDraft() == draftState())
    // The new attribute and entity are usable.
    let ctx = v2.container.viewContext
    let record = try #require(try ctx.fetch(NSFetchRequest<NSManagedObject>(entityName: "SolveRecord")).first)
    record.setValue("first solve", forKey: "notes")
    NSEntityDescription.insertNewObject(forEntityName: "Tag", into: ctx).setValue("practice", forKey: "name")
    try ctx.save()
}

@MainActor
@Test func aNewerStoreIsRejectedNotDamaged() throws {
    let url = try tempURL()
    do {
        let v1 = try SolveStore(url: url)
        try v1.add(sample(0))
    }
    _ = try SolveStore(url: url, version: 2, model: withDummyV2)
    #expect(throws: PersistenceError.newerSchema(2)) { try SolveStore(url: url) }
    #expect(try SolveStore(url: url, version: 2, model: withDummyV2).records().count == 1)
}

@Test func currentSchemaIsKnown() {
    #expect(PersistenceSchema.model(version: PersistenceSchema.current) != nil)
    #expect(PersistenceSchema.model(version: PersistenceSchema.current + 1) == nil)
}

// S1-18: views reload History when the records change.
@MainActor
@Test func recordsRevisionCountsEveryChange() throws {
    let store = try SolveStore(url: nil)
    #expect(store.recordsRevision == 0)
    let record = SolveRecord(source: "editor", initialFacelets: "x", moves: ["R"])
    try store.add(record)
    try store.add(SolveRecord(source: "demo", initialFacelets: "y", moves: ["U"]))
    #expect(store.recordsRevision == 2)
    try store.deleteRecord(id: record.id)
    #expect(store.recordsRevision == 3)
    #expect(try store.records().count == 1)
    try store.deleteAll()
    #expect(store.recordsRevision == 4)
    #expect(try store.records().isEmpty)
    #expect(try store.loadDraft() == nil)
}

// S1-21: a draft written by a newer session spec is not restored.
@MainActor
@Test func aDraftFromANewerSessionSpecIsNotRestored() throws {
    let store = try SolveStore(url: nil)
    var state = SessionState()
    state.screen = .review
    state.draft = Draft(facelets: "X", source: "editor")
    try store.saveDraft(state)
    #expect(try store.loadDraft()?.screen == .review)
    let draft = try #require(try store.container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "Draft")).first)
    draft.setValue(Int16(sessionSpecVersion + 1), forKey: "sessionSpecVersion")
    try store.container.viewContext.save()
    #expect(try store.loadDraft() == nil)
}
