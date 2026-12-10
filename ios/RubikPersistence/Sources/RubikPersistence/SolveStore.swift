import CoreData
import Foundation
import Observation
import RubikSession

/// A completed solve (TDD §9).
public struct SolveRecord: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var createdAt: Date
    public var source: String
    /// Version of the facelet string format (TDD §6); 1 = 54 letters, URFDLB.
    public var faceletsFormat: Int
    public var initialFacelets: String
    public var targetFacelets: String?
    public var scramble: String?
    public var moves: [String]
    public var method: String
    public var solveDurationMs: Int?
    public var penalty: String?
    public var computeTimeMs: Int?

    public init(id: UUID = UUID(), createdAt: Date = Date(), source: String, faceletsFormat: Int = 1,
                initialFacelets: String, targetFacelets: String? = nil, scramble: String? = nil, moves: [String],
                method: String = "kociemba", solveDurationMs: Int? = nil, penalty: String? = nil,
                computeTimeMs: Int? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.source = source
        self.faceletsFormat = faceletsFormat
        self.initialFacelets = initialFacelets
        self.targetFacelets = targetFacelets
        self.scramble = scramble
        self.moves = moves
        self.method = method
        self.solveDurationMs = solveDurationMs
        self.penalty = penalty
        self.computeTimeMs = computeTimeMs
    }
}

public enum PersistenceError: Error, Equatable {
    /// The store was written by a newer schema than this build knows (e.g. after a downgrade).
    case newerSchema(Int)
    case unknownSchema(Int)
    case loadFailed(String)
}

/// Local persistence with Core Data: solve records and the in-progress draft (TDD §5.2, §9).
/// Doubles as the session runner's `SessionStore`.
@MainActor
@Observable
public final class SolveStore: SessionStore {
    @ObservationIgnored public let container: NSPersistentContainer
    /// Bumped on every change to the records, so views can reload.
    public private(set) var recordsRevision = 0
    private var context: NSManagedObjectContext { container.viewContext }

    /// The default on-disk location: Application Support/RubikSolver/Solves.sqlite.
    public static func defaultURL() throws -> URL {
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appendingPathComponent("RubikSolver", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("Solves.sqlite")
    }

    /// Opens (creating or migrating) the store at `url`, or an in-memory store if nil.
    /// `version` and `model` exist for migration tests; the app uses the defaults.
    public init(url: URL?, version: Int = PersistenceSchema.current,
                model: (Int) -> NSManagedObjectModel? = PersistenceSchema.model) throws {
        guard let target = model(version) else { throw PersistenceError.unknownSchema(version) }
        if let url { try Self.migrateIfNeeded(url: url, to: version, model: model) }
        container = NSPersistentContainer(name: "Solves", managedObjectModel: target)
        let description = NSPersistentStoreDescription(url: url ?? URL(fileURLWithPath: "/dev/null"))
        if url == nil { description.type = NSInMemoryStoreType }
        description.shouldAddStoreAsynchronously = false
        description.shouldMigrateStoreAutomatically = false
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw PersistenceError.loadFailed(String(describing: loadError)) }
        if let store = container.persistentStoreCoordinator.persistentStores.first {
            var metadata = store.metadata ?? [:]
            metadata[PersistenceSchema.metadataKey] = version
            store.metadata = metadata
        }
        try context.save()  // writes the metadata of a new store
    }

    /// Schema version recorded in the store at `url`, or nil if there is no store yet.
    public static func storedVersion(at url: URL) throws -> Int? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: url, options: nil)
        return metadata[PersistenceSchema.metadataKey] as? Int ?? 1
    }

    /// Migrates the store at `url` one version at a time up to `target`, with inferred
    /// (lightweight) mappings between consecutive models.
    static func migrateIfNeeded(url: URL, to target: Int, model: (Int) -> NSManagedObjectModel?) throws {
        guard var version = try storedVersion(at: url) else { return }
        if version > target { throw PersistenceError.newerSchema(version) }
        while version < target {
            guard let source = model(version), let destination = model(version + 1) else {
                throw PersistenceError.unknownSchema(version + 1)
            }
            let mapping = try NSMappingModel.inferredMappingModel(forSourceModel: source, destinationModel: destination)
            let manager = NSMigrationManager(sourceModel: source, destinationModel: destination)
            let temp = url.deletingLastPathComponent()
                .appendingPathComponent("migrating-\(UUID().uuidString).sqlite")
            try manager.migrateStore(from: url, sourceType: NSSQLiteStoreType, options: nil, with: mapping,
                                     toDestinationURL: temp, destinationType: NSSQLiteStoreType,
                                     destinationOptions: nil)
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: destination)
            try coordinator.replacePersistentStore(at: url, destinationOptions: nil, withPersistentStoreFrom: temp,
                                                   sourceOptions: nil, type: .sqlite)
            try coordinator.destroyPersistentStore(at: temp, type: .sqlite, options: nil)
            version += 1
            let store = try coordinator.addPersistentStore(type: .sqlite, at: url)
            var metadata = store.metadata ?? [:]
            metadata[PersistenceSchema.metadataKey] = version
            coordinator.setMetadata(metadata, for: store)
            let ctx = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
            ctx.persistentStoreCoordinator = coordinator
            try ctx.save()
            try coordinator.remove(store)
        }
    }

    // MARK: Records

    public func add(_ record: SolveRecord) throws {
        let o = NSEntityDescription.insertNewObject(forEntityName: "SolveRecord", into: context)
        o.setValue(record.id, forKey: "id")
        o.setValue(record.createdAt, forKey: "createdAtUtc")
        o.setValue(record.source, forKey: "source")
        o.setValue(Int16(record.faceletsFormat), forKey: "faceletsFormat")
        o.setValue(record.initialFacelets, forKey: "initialFacelets")
        o.setValue(record.targetFacelets, forKey: "targetFacelets")
        o.setValue(record.scramble, forKey: "scramble")
        o.setValue(record.moves.joined(separator: " "), forKey: "moves")
        o.setValue(record.method, forKey: "method")
        o.setValue(record.solveDurationMs.map { Int64($0) }, forKey: "solveDurationMs")
        o.setValue(record.penalty, forKey: "penalty")
        o.setValue(record.computeTimeMs.map { Int64($0) }, forKey: "computeTimeMs")
        try context.save()
        recordsRevision += 1
    }

    /// All records, newest first.
    public func records() throws -> [SolveRecord] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "SolveRecord")
        request.sortDescriptors = [NSSortDescriptor(key: "createdAtUtc", ascending: false)]
        return try context.fetch(request).map { o in
            SolveRecord(
                id: o.value(forKey: "id") as? UUID ?? UUID(),
                createdAt: o.value(forKey: "createdAtUtc") as? Date ?? .distantPast,
                source: o.value(forKey: "source") as? String ?? "",
                faceletsFormat: Int(o.value(forKey: "faceletsFormat") as? Int16 ?? 1),
                initialFacelets: o.value(forKey: "initialFacelets") as? String ?? "",
                targetFacelets: o.value(forKey: "targetFacelets") as? String,
                scramble: o.value(forKey: "scramble") as? String,
                moves: (o.value(forKey: "moves") as? String ?? "").split(separator: " ").map(String.init),
                method: o.value(forKey: "method") as? String ?? "",
                solveDurationMs: (o.value(forKey: "solveDurationMs") as? Int64).map(Int.init),
                penalty: o.value(forKey: "penalty") as? String,
                computeTimeMs: (o.value(forKey: "computeTimeMs") as? Int64).map(Int.init))
        }
    }

    public func deleteRecord(id: UUID) throws {
        let request = NSFetchRequest<NSManagedObject>(entityName: "SolveRecord")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        for o in try context.fetch(request) { context.delete(o) }
        try context.save()
        recordsRevision += 1
    }

    /// Deletes every record and the draft (Settings › Delete all data).
    public func deleteAll() throws {
        for entity in ["SolveRecord", "Draft"] {
            for o in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: entity)) { context.delete(o) }
        }
        try context.save()
        recordsRevision += 1
    }

    // MARK: Draft

    /// The stored session state, or nil if there is none or a newer session spec wrote it
    /// (after a downgrade it may mean something this build doesn't know).
    public func loadDraft() throws -> SessionState? {
        guard let o = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Draft")).first,
              let data = o.value(forKey: "stateJSON") as? Data else { return nil }
        if let written = o.value(forKey: "sessionSpecVersion") as? Int16, Int(written) > sessionSpecVersion {
            return nil
        }
        return try JSONDecoder().decode(SessionState.self, from: data)
    }

    public func saveDraft(_ state: SessionState) throws {
        let existing = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Draft")).first
        let o = existing ?? NSEntityDescription.insertNewObject(forEntityName: "Draft", into: context)
        o.setValue(try JSONEncoder().encode(state), forKey: "stateJSON")
        o.setValue(Int16(sessionSpecVersion), forKey: "sessionSpecVersion")
        o.setValue(Date(), forKey: "updatedAtUtc")
        try context.save()
    }

    // MARK: SessionStore

    /// Last persistence error, for diagnostics; the session keeps working without storage.
    public private(set) var lastError: Error?

    public func persistDraft(_ state: SessionState) { record { try saveDraft(state) } }
    public func persistPlayer(_ state: SessionState) { record { try saveDraft(state) } }
    public func clearDraft() {
        record {
            for o in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "Draft")) { context.delete(o) }
            try context.save()
        }
    }

    public func saveRecord(_ state: SessionState) {
        guard let player = state.player else { return }
        record {
            try add(SolveRecord(source: state.draft?.source ?? "unknown", initialFacelets: player.start,
                                moves: player.moves))
            try saveDraft(state)
        }
    }

    private func record(_ body: () throws -> Void) {
        do { try body() } catch { lastError = error }
    }
}
