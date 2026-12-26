import AVFoundation
import UIKit

/// Haptics and sound for the events of TDD §3.4. Haptics are on and sound is off by default;
/// both have in-app switches. UIKit feedback generators do nothing when the system haptics
/// setting is off, and the ambient audio session stays silent with the ring/silent switch,
/// so the system settings are honoured too. Nothing is conveyed by sound or haptics alone.
enum Feedback {
    static let hapticsKey = "feedback.haptics"
    static let soundKey = "feedback.sound"

    enum Event: Equatable {
        /// A move was committed in the player.
        case turn
        /// Validation found the cube invalid.
        case failure
        /// The last move was committed.
        case solved
        /// A face was captured in the scan.
        case captured
    }

    enum Haptic: Equatable { case light, medium, warning, success }

    /// What to play for `event` with the given switches (TDD §3.4 table).
    static func plan(_ event: Event, haptics: Bool, sound: Bool) -> (haptic: Haptic?, sound: String?) {
        let haptic: Haptic
        let file: String?
        switch event {
        case .turn: (haptic, file) = (.light, "turn")
        case .failure: (haptic, file) = (.warning, nil)
        case .solved: (haptic, file) = (.success, "solved")
        case .captured: (haptic, file) = (.medium, "shutter")
        }
        return (haptics ? haptic : nil, sound ? file : nil)
    }

    @MainActor static func play(_ event: Event) { FeedbackPlayer.shared.play(event) }
}

@MainActor
final class FeedbackPlayer {
    static let shared = FeedbackPlayer()
    private var players: [String: AVAudioPlayer] = [:]
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let notification = UINotificationFeedbackGenerator()

    func play(_ event: Feedback.Event) {
        let defaults = UserDefaults.standard
        let haptics = defaults.object(forKey: Feedback.hapticsKey) as? Bool ?? true
        let sound = defaults.bool(forKey: Feedback.soundKey)
        let plan = Feedback.plan(event, haptics: haptics, sound: sound)
        switch plan.haptic {
        case .light: light.impactOccurred()
        case .medium: medium.impactOccurred()
        case .warning: notification.notificationOccurred(.warning)
        case .success: notification.notificationOccurred(.success)
        case nil: break
        }
        if let name = plan.sound { playSound(name) }
    }

    private func playSound(_ name: String) {
        if players[name] == nil {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return }
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            players[name] = try? AVAudioPlayer(contentsOf: url)
        }
        guard let player = players[name] else { return }
        player.currentTime = 0
        player.play()
    }
}
