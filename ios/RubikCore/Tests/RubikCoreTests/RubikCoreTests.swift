import CRubikCore
import Testing

@testable import RubikCore

@Test func apiVersionMatchesHeaderConstants() {
    let expected = "\(RUBIK_API_VERSION_MAJOR).\(RUBIK_API_VERSION_MINOR).\(RUBIK_API_VERSION_PATCH)"
    #expect(RubikCore.apiVersion == expected)
}
