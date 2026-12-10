import SwiftUI

/// Settings (TDD §2.3). S1-09 provides the appearance choice; S1-19 adds the other settings.
struct SettingsView: View {
    @AppStorage(ThemePreference.storageKey) private var theme: ThemePreference = .system
    @AppStorage(CoachOverlay.seenKey) private var coachSeen = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Picker(selection: $theme) {
                    ForEach(ThemePreference.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    Text(Strings.settingsTheme)
                }
                .pickerStyle(.inline)
                .accessibilityIdentifier("settings.theme")

                Section {
                    Button(Strings.settingsCoach) { coachSeen = false }
                        .disabled(!coachSeen)
                        .accessibilityIdentifier("settings.coach")
                }

                #if DEBUG
                Section {
                    NavigationLink("Bridge spike") { BridgeSpikeView() }
                    NavigationLink("Design tokens") { TokenPreviewView() }
                    NavigationLink("Renderer spike") { RendererSpikeView() }
                    NavigationLink("Session controller") { SessionSpikeView() }
                } header: {
                    Text(Strings.settingsDeveloper)
                }
                #endif
            }
            .navigationTitle(Text(Strings.settingsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(Strings.settingsDone)
                    }
                    .accessibilityIdentifier("settings.done")
                }
            }
        }
    }
}

#Preview {
    SettingsView()
}
