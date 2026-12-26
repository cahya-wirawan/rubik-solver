import Foundation
import Testing

@testable import RubikSolver

@Test func feedbackFollowsTheTDDTable() {
    #expect(Feedback.plan(.turn, haptics: true, sound: true) == (.light, "turn"))
    #expect(Feedback.plan(.failure, haptics: true, sound: true) == (.warning, nil))
    #expect(Feedback.plan(.solved, haptics: true, sound: true) == (.success, "solved"))
    #expect(Feedback.plan(.captured, haptics: true, sound: true) == (.medium, "shutter"))
}

@Test func inAppSwitchesTurnEachChannelOff() {
    #expect(Feedback.plan(.turn, haptics: false, sound: true) == (nil, "turn"))
    #expect(Feedback.plan(.solved, haptics: true, sound: false) == (.success, nil))
    #expect(Feedback.plan(.solved, haptics: false, sound: false) == (nil, nil))
}

@Test func bothSoundsAreBundled() {
    for name in ["turn", "solved"] {
        #expect(Bundle.main.url(forResource: name, withExtension: "wav") != nil, "\(name).wav")
    }
}
