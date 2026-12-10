import SwiftUI

/// Solving (TDD §2.3): indeterminate progress on the cube itself, Cancel always available, and
/// "Still working" once the search has run for a second. A result for an older request never
/// reaches this screen: the session controller drops it as stale.
struct SolvingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stillWorking = false
    @State private var pulsing = false

    static let stillWorkingAfter: Duration = .seconds(1)

    var body: some View {
        ScrollView {
        VStack(spacing: Tokens.Spacing.unit * 6) {
            if let draft = model.session.state.draft {
                CubeNetView(facelets: draft.facelets, stickerSize: 18)
                    .opacity(pulsing ? 0.45 : 1)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                               value: pulsing)
                    .accessibilityElement()
                    .accessibilityLabel(Text(Strings.solvingA11y))
            }
            VStack(spacing: Tokens.Spacing.unit * 2) {
                if reduceMotion || stillWorking { ProgressView() }
                if stillWorking {
                    Text(Strings.solvingStill)
                        .font(.headline)
                        .accessibilityIdentifier("solving.still")
                    Text(Strings.solvingStillBody)
                        .font(.footnote)
                        .foregroundStyle(Tokens.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Button(Strings.solvingCancel, role: .cancel) { model.session.send(.cancel) }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("solving.cancel")
        }
        .padding(Tokens.Spacing.unit * 4)
        .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(Text(Strings.solvingTitle))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        // Restarts per request, so a retry gets its own second before "Still working".
        .task(id: model.session.state.solve?.requestID) {
            stillWorking = false
            pulsing = !reduceMotion
            try? await Task.sleep(for: Self.stillWorkingAfter)
            guard !Task.isCancelled else { return }
            stillWorking = true
            UIAccessibility.post(notification: .announcement, argument: String(localized: Strings.solvingStill))
        }
    }
}
