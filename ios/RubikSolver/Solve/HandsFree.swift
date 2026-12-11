import AVFoundation
import SwiftUI

/// Hands-free playback settings (TDD §2.5, §8, S2-05): autoplay dwell, tap anywhere for the
/// next move, and spoken moves.
enum HandsFree {
    static let dwellKey = "player.dwell"
    static let dwellDefault = 2
    static let dwellRange = 1...5
    static let speakKey = "player.speak"
    static let tapAnywhereKey = "player.tapanywhere"

    /// How long autoplay waits on a move: the turn animation, then the dwell.
    static func wait(dwell: Int, turn: TimeInterval) -> Duration {
        .milliseconds(Int((turn + Double(dwell.clamped(to: dwellRange))) * 1000))
    }
}

/// Reads moves aloud with on-device speech synthesis; needs no permission (TDD §8).
@MainActor
final class MoveSpeaker {
    static let shared = MoveSpeaker()
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.language.languageCode?.identifier)
        synthesizer.speak(utterance)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
