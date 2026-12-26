import RubikPersistence
import SwiftUI
import UniformTypeIdentifiers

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
    @AppStorage(ScanModel.autoCaptureKey) private var autoCapture = true
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var confirmingDeleteAll = false
    @State private var deletedAll = false
    @State private var exports: (json: URL, csv: URL)?
    @State private var importing = false
    @State private var importMessage: LocalizedStringResource?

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
                    Toggle(isOn: $autoCapture) { Text(Strings.settingsAutocapture) }
                        .accessibilityIdentifier("settings.autocapture")
                    Text(Strings.settingsAutocaptureFooter)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Tokens.Colors.textSecondary)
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
                    NavigationLink { LicencesView() } label: { Text(Strings.settingsLicences) }
                        .accessibilityIdentifier("settings.licences")
                    LabeledContent {
                        Text(Self.appVersion).accessibilityIdentifier("settings.version")
                    } label: {
                        Text(Strings.settingsVersion)
                    }
                }

                Section {
                    Button(role: .destructive) { confirmingDeleteAll = true } label: {
                        Text(deletedAll ? Strings.settingsDeleteallDone : Strings.settingsDeleteall)
                    }
                    .disabled(model.store == nil || deletedAll)
                    .accessibilityIdentifier("settings.deleteall")
                    .confirmationDialog(Text(Strings.settingsDeleteallConfirm), isPresented: $confirmingDeleteAll,
                                        titleVisibility: .visible) {
                        Button(role: .destructive) {
                            deletedAll = (try? model.deleteAllData()) != nil
                        } label: { Text(Strings.settingsDeleteallAction) }
                            .accessibilityIdentifier("settings.deleteall.confirm")
                    }
                    Text(Strings.settingsDataFooter)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                    // Two plain rows rather than a menu: Form menus don't scale with Dynamic Type.
                    // The rows stay in place (disabled) while there is nothing to export.
                    ShareLink(item: exports?.json ?? HistoryTransfer.placeholder) { Text(Strings.settingsExportJson) }
                        .disabled(exports == nil)
                        .accessibilityIdentifier("settings.export.json")
                    ShareLink(item: exports?.csv ?? HistoryTransfer.placeholder) { Text(Strings.settingsExportCsv) }
                        .disabled(exports == nil)
                        .accessibilityIdentifier("settings.export.csv")
                    Button { importing = true } label: { Text(Strings.settingsImport) }
                        .disabled(model.store == nil)
                        .accessibilityIdentifier("settings.import")
                } header: {
                    Text(Strings.settingsData)
                }
                .task(id: model.store?.recordsRevision) {
                    guard let records = try? model.store?.records(), !records.isEmpty else {
                        exports = nil
                        return
                    }
                    exports = HistoryTransfer.writeExports(records)
                }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                    importFile(result)
                }
                .alert(Text(importMessage ?? Strings.importFailed), isPresented: Binding(
                    get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                    Button(Strings.settingsDone) {}
                }


                #if DEBUG
                Section {
                    NavigationLink("Bridge spike") { BridgeSpikeView() }
                    NavigationLink("Camera pipeline") { CameraSoakView() }
                    NavigationLink("Scan recorder") { ScanRecorderView() }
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

extension SettingsView {
    /// Reads a picked file (security-scoped), then parses, checks and stores it.
    fileprivate func importFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result, let store = model.store else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= HistoryExport.maxBytes, let data = try? Data(contentsOf: url),
              let outcome = try? HistoryTransfer.importFile(data, into: store) else {
            importMessage = Strings.importFailed
            return
        }
        importMessage = Strings.importResult(outcome.added, outcome.skipped)
    }
}

extension SettingsView {
    /// "0.2.0 (412)": the marketing version from `VERSION` and the build number
    /// (docs/VERSIONING.md), as App Store Connect and TestFlight show them.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
