import RubikCore
import Testing

@testable import RubikSolver

@Test func appLinksTheCore() {
    #expect(!RubikCore.apiVersion.isEmpty)
}

@Test func sampleInputProducesStructuredFailuresFromTheCore() {
    guard case .failures(let failures) = Outcome(facelets: ContentView.sample) else {
        Issue.record("expected failures from the core")
        return
    }
    #expect(failures.map(\.summary) == ["U appears 8 times, expected 9", "R appears 10 times, expected 9"])
    #expect(failures[1].positions == [0, 9, 10, 11, 12, 13, 14, 15, 16, 17])
}

@Test func stepOneCleanInputIsNotShownAsValid() {
    #expect(Outcome(facelets: "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB") == .passedImplementedChecks)
}
