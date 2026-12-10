import SwiftUI

/// Top-level destinations (TDD §2.1). Release 1 ships Solve and History only; Learn and
/// Practice appear when they have content, never as disabled tabs.
enum Destination: String, CaseIterable {
    case solve
    case history
}

/// The app's root: a tab bar with the release-1 destinations. Settings opens as a sheet from
/// the Solve and History headers. The appearance setting applies to the whole window live.
struct AppShell: View {
    @AppStorage(ThemePreference.storageKey) private var theme: ThemePreference = .system
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.destination) {
            Tab(value: Destination.solve) {
                SolveFlowView()
            } label: {
                Label(Strings.tabSolve, systemImage: "cube")
            }
            .accessibilityIdentifier("tab.solve")

            Tab(value: Destination.history) {
                HistoryView()
            } label: {
                Label(Strings.tabHistory, systemImage: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier("tab.history")
        }
        .onAppear { theme.apply() }
        .onChange(of: theme) { _, newValue in newValue.apply() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.persistForBackground() }
        }
    }
}

/// A screen with Settings reachable from its header, as Solve and History need (TDD §2.1).
struct WithSettingsButton: ViewModifier {
    @State private var showingSettings = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label(Strings.settingsTitle, systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("settings.open")
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
    }
}

extension View {
    func settingsInHeader() -> some View { modifier(WithSettingsButton()) }
}

#Preview {
    AppShell()
        .environment(AppModel(arguments: ["-in-memory-store"]))
}
