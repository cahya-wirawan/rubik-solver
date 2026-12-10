import CoreData

// Core Data schema (TDD §9, S1-11), built in code so the same model compiles under SwiftPM and
// Xcode and each version is an explicit, testable value. Every schema change adds a new
// version here (never edits an old one), bumps `PersistenceSchema.current`, and gets a
// migration test from the previous version.

public enum PersistenceSchema {
    /// Schema version the app writes. Stored in the store's metadata under `metadataKey`.
    public static let current = 1
    public static let metadataKey = "RubikSchemaVersion"

    /// The model for `version`; only versions this build knows.
    public static func model(version: Int) -> NSManagedObjectModel? {
        switch version {
        case 1: return v1
        default: return nil
        }
    }

    /// Version 1: solve records and the in-progress draft.
    public static let v1: NSManagedObjectModel = {
        let model = NSManagedObjectModel()
        model.versionIdentifiers = ["1"]
        model.entities = [solveRecordEntity(), draftEntity()]
        return model
    }()

    /// SolveRecord, TDD §9: initial facelets with their format version, optional target and
    /// scramble, solution moves, method, optional physical solve time and penalty, and the
    /// solver compute time kept separate from the timer.
    public static func solveRecordEntity(extra: [NSAttributeDescription] = []) -> NSEntityDescription {
        let e = NSEntityDescription()
        e.name = "SolveRecord"
        e.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        e.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("createdAtUtc", .dateAttributeType),
            attribute("source", .stringAttributeType),
            attribute("faceletsFormat", .integer16AttributeType),
            attribute("initialFacelets", .stringAttributeType),
            attribute("targetFacelets", .stringAttributeType, optional: true),
            attribute("scramble", .stringAttributeType, optional: true),
            attribute("moves", .stringAttributeType),
            attribute("method", .stringAttributeType),
            attribute("solveDurationMs", .integer64AttributeType, optional: true),
            attribute("penalty", .stringAttributeType, optional: true),
            attribute("computeTimeMs", .integer64AttributeType, optional: true),
            attribute("timeSource", .stringAttributeType, optional: true),
        ] + extra
        return e
    }

    /// The single in-progress draft: the session state as JSON (TDD §5.2 restoration), kept
    /// apart from completed records (TDD §9).
    public static func draftEntity() -> NSEntityDescription {
        let e = NSEntityDescription()
        e.name = "Draft"
        e.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        e.properties = [
            attribute("stateJSON", .binaryDataAttributeType),
            attribute("sessionSpecVersion", .integer16AttributeType),
            attribute("updatedAtUtc", .dateAttributeType),
        ]
        return e
    }

    public static func attribute(_ name: String, _ type: NSAttributeType, optional: Bool = false) -> NSAttributeDescription {
        let a = NSAttributeDescription()
        a.name = name
        a.attributeType = type
        a.isOptional = optional
        return a
    }
}
