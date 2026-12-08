import RubikCore
import Testing

@testable import RubikSolver

@Test func appLinksTheCore() {
    #expect(!RubikCore.apiVersion.isEmpty)
}
