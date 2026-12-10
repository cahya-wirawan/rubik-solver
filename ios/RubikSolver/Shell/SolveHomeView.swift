import SwiftUI

/// Solve home (TDD §2.3). S1-09 provides the destination; the entry actions, resume card,
/// recent solves, and demo cube arrive in S1-12.
struct SolveHomeView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(Strings.solveIntro)
                    .font(.body)
                    .foregroundStyle(Tokens.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Tokens.Spacing.unit * 4)
            }
            .background(Tokens.Colors.surface)
            .navigationTitle(Text(Strings.solveTitle))
            .settingsInHeader()
        }
    }
}

#Preview {
    SolveHomeView()
}
