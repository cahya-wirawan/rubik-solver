import SwiftUI

/// History (TDD §2.3). Until persistence arrives (S1-11, S1-18) it always shows the empty
/// state, which explains that solves stay on the device.
struct HistoryView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label {
                    Text(Strings.historyEmptyTitle)
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                }
            } description: {
                Text(Strings.historyEmptyBody)
            }
            .background(Tokens.Colors.surface)
            .navigationTitle(Text(Strings.historyTitle))
            .settingsInHeader()
        }
    }
}

#Preview {
    HistoryView()
}
