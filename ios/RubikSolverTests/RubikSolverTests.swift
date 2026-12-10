import Foundation
import RubikCore
import SwiftUI
import Testing

@testable import RubikSolver

@Test func appLinksTheCore() {
    #expect(!RubikCore.apiVersion.isEmpty)
}

@MainActor @Test func sampleInputProducesStructuredFailuresFromTheCore() {
    guard case .failures(let failures) = Outcome(facelets: BridgeSpikeView.sample) else {
        Issue.record("expected failures from the core")
        return
    }
    #expect(failures.map(\.summary) == ["U appears 8 times, expected 9", "R appears 10 times, expected 9"])
    #expect(failures[1].positions == [0, 9, 10, 11, 12, 13, 14, 15, 16, 17])
}

@Test func solvedInputIsValid() {
    #expect(Outcome(facelets: "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB") == .failures([]))
}

@Test func themePreferenceMapsToColorSchemes() {
    #expect(ThemePreference.system.colorScheme == nil)
    #expect(ThemePreference.light.colorScheme == .light)
    #expect(ThemePreference.dark.colorScheme == .dark)
    #expect(ThemePreference(rawValue: "dark") == .dark)
}

@Test func releaseOneShowsExactlySolveAndHistory() {
    #expect(Destination.allCases == [.solve, .history])
}

@Test func stringsResolveInEnglishAndGerman() {
    var german = Strings.tabHistory
    german.locale = Locale(identifier: "de")
    #expect(String(localized: german) == "Verlauf")
    var english = Strings.tabHistory
    english.locale = Locale(identifier: "en")
    #expect(String(localized: english) == "History")
}

@Test func bundleDeclaresTheLaunchLanguages() {
    let languages = Set(Bundle.main.localizations)  // the host app in hosted unit tests
    #expect(languages.isSuperset(of: ["en", "de"]))
}
