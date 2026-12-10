import SwiftUI
import UIKit

/// The user's appearance choice (TDD §2.3 Settings). Stored in UserDefaults; see the
/// UserDefaults entry in PrivacyInfo.xcprivacy.
enum ThemePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "theme"

    var id: String { rawValue }

    /// nil follows the system setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Applies the choice to every window of the app, including open sheets. SwiftUI's
    /// preferredColorScheme does not switch back to the system setting live, so the window's
    /// interface style is set instead.
    @MainActor func apply() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.overrideUserInterfaceStyle = interfaceStyle }
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .system: Strings.settingsThemeSystem
        case .light: Strings.settingsThemeLight
        case .dark: Strings.settingsThemeDark
        }
    }
}
