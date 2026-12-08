import CRubikCore
import Testing

@testable import RubikCore

private let solved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"

@Test func apiVersionMatchesHeaderConstants() {
    let expected = "\(RUBIK_API_VERSION_MAJOR).\(RUBIK_API_VERSION_MINOR).\(RUBIK_API_VERSION_PATCH)"
    #expect(RubikCore.apiVersion == expected)
}

@Test func colourCountFailuresCrossTheBridge() throws {
    let input = "R" + solved.dropFirst()
    let failures = try RubikCore.validate(input)
    #expect(failures == [
        ValidationFailure(kind: .colorCount, symbol: "U", count: 8, positions: []),
        ValidationFailure(kind: .colorCount, symbol: "R", count: 10, positions: [0] + Array(9...17)),
    ])
}

@Test func wrongLengthReportsTheLength() throws {
    let failures = try RubikCore.validate(String(solved.prefix(53)))
    #expect(failures == [ValidationFailure(kind: .wrongLength, symbol: nil, count: 53, positions: [])])
}

@Test func emptyInputIsAWrongLengthNotACrash() throws {
    let failures = try RubikCore.validate("")
    #expect(failures.map(\.kind) == [.wrongLength])
}

@Test func unknownAndCentreFailuresKeepTheirPositions() throws {
    var chars = Array(solved)
    chars[0] = "x"
    chars[13] = "F"
    let failures = try RubikCore.validate(String(chars))
    #expect(failures.first == ValidationFailure(kind: .unknownSticker, symbol: nil, count: 0, positions: [0]))
    #expect(failures.contains(ValidationFailure(kind: .wrongCenter, symbol: "R", count: 0, positions: [13])))
}

@Test func nonASCIIInputIsHandledByteWise() throws {
    // "é" is two UTF-8 bytes, so 53 characters become 54 bytes, both unknown.
    let failures = try RubikCore.validate("é" + solved.dropFirst(2))
    #expect(failures.first?.kind == .unknownSticker)
    #expect(failures.first?.positions == [0, 1])
}

@Test func stepOneCleanStateIsNotReportedValid() {
    #expect(throws: RubikCoreError.notImplemented) {
        try RubikCore.validate(solved)
    }
}

@Test func unknownKindsAreKeptNotDropped() {
    #expect(ValidationFailure.Kind(999) == .unrecognized(999))
}
