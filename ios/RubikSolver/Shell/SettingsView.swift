import SwiftUI

/// Settings (TDD §2.3). S1-09 provides the appearance choice; S1-19 adds the other settings.
struct SettingsView: View {
    @AppStorage(ThemePreference.storageKey) private var theme: ThemePreference = .system
    @AppStorage(CoachOverlay.seenKey) private var coachSeen = false
    @AppStorage(GlyphOverlay.key) private var glyphs = GlyphOverlay.defaultValue
    @AppStorage(InstructionStyle.key) private var style: InstructionStyle = .sentences
    @AppStorage(PlayerCube.key) private var cube3D = PlayerCube.defaultValue
    @AppStorage(PlaybackSpeed.key) private var speed = PlaybackSpeed.defaultValue
    @AppStorage(HandsFree.dwellKey) private var dwell = HandsFree.dwellDefault
    @AppStorage(HandsFree.speakKey) private var speak = false
    @AppStorage(HandsFree.tapAnywhereKey) private var tapAnywhere = false
    @AppStorage(Feedback.hapticsKey) private var haptics = true
    @AppStorage(Feedback.soundKey) private var sound = false
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var confirmingDeleteAll = false
    @State private var deletedAll = false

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
                    Toggle(isOn: $glyphs) { Text(Strings.settingsGlyphs) }
                        .accessibilityIdentifier("settings.glyphs")
                    Text(Strings.settingsGlyphsFooter)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                    Picker(selection: $style) {
                        ForEach(InstructionStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Text(Strings.playerStyle)
                    }
                    .accessibilityIdentifier("settings.style")
                } header: {
                    Text(Strings.settingsCube)
                }

                Section {
                    Toggle(isOn: $cube3D) { Text(Strings.settingsCube3d) }
                        .accessibilityIdentifier("settings.cube3d")
                    Picker(selection: $speed) {
                        ForEach(PlaybackSpeed.options, id: \.self) { Text(PlaybackSpeed.label($0)).tag($0) }
                    } label: {
                        Text(Strings.playerSpeed)
                    }
                    .accessibilityIdentifier("settings.speed")
                    Stepper(value: $dwell, in: HandsFree.dwellRange) { Text(Strings.settingsDwell(dwell)) }
                        .accessibilityIdentifier("settings.dwell")
                    Toggle(isOn: $speak) { Text(Strings.settingsSpeak) }
                        .accessibilityIdentifier("settings.speak")
                    Toggle(isOn: $tapAnywhere) {
                        // Long enough to need a second line at larger sizes; let it wrap.
                        Text(Strings.settingsTapanywhere).fixedSize(horizontal: false, vertical: true)
                    }
                        .accessibilityIdentifier("settings.tapanywhere")
                } header: {
                    Text(Strings.settingsPlayback)
                }

                Section {
                    Toggle(isOn: $haptics) { Text(Strings.settingsHaptics) }
                        .accessibilityIdentifier("settings.haptics")
                    Toggle(isOn: $sound) { Text(Strings.settingsSound) }
                        .accessibilityIdentifier("settings.sound")
                } header: {
                    Text(Strings.settingsFeedback)
                }

                Section {
                    Button(Strings.settingsCoach) { coachSeen = false }
                        .disabled(!coachSeen)
                        .accessibilityIdentifier("settings.coach")
                }

                Section {
                    Button(role: .destructive) { confirmingDeleteAll = true } label: {
                        Text(deletedAll ? Strings.settingsDeleteallDone : Strings.settingsDeleteall)
                    }
                    .disabled(model.store == nil || deletedAll)
                    .accessibilityIdentifier("settings.deleteall")
                    Text(Strings.settingsDataFooter)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                    NavigationLink { LicencesView() } label: { Text(Strings.settingsLicences) }
                        .accessibilityIdentifier("settings.licences")
                    .confirmationDialog(Text(Strings.settingsDeleteallConfirm), isPresented: $confirmingDeleteAll,
                                        titleVisibility: .visible) {
                        Button(role: .destructive) {
                            deletedAll = (try? model.deleteAllData()) != nil
                        } label: { Text(Strings.settingsDeleteallAction) }
                            .accessibilityIdentifier("settings.deleteall.confirm")
                    }
                } header: {
                    Text(Strings.settingsData)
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
    SettingsView().environment(AppModel(arguments: ["-in-memory-store"]))
}
