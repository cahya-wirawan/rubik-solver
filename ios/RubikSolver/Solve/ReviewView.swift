import RubikCore
import RubikSession
import SwiftUI
import UIKit

/// Review (TDD §2.3): the six faces, the validation result with the §2.4 message and action,
/// and Solve for a valid cube. A failed solve comes back here with its §2.4 message.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @State private var showingHelp = false
    @State private var copiedID: String?
    @State private var repairing = false

    var body: some View {
        let session = model.session
        let state = session.state
        let facelets = state.draft?.facelets ?? ""
        let message = Self.message(for: state, facelets: facelets)
        ScrollView {
            VStack(spacing: Tokens.Spacing.unit * 5) {
                CubeNetView(facelets: facelets, stickerSize: 22, highlighted: message?.highlighted ?? [])
                    .accessibilityIdentifier("review.net")
                if let message {
                    FailureCard(message: message, copiedID: copiedID, busy: repairing) { perform($0, message: message) }
                } else if state.validation == nil {
                    ProgressView { Text(Strings.reviewChecking) }
                } else {
                    Label { Text(Strings.reviewValid) } icon: { Image(systemName: "checkmark.circle.fill") }
                        .foregroundStyle(Tokens.Colors.success)
                        .accessibilityIdentifier("review.valid")
                }
            }
            .padding(Tokens.Spacing.unit * 4)
        }
        .safeAreaInset(edge: .bottom) {
            if state.validation?.valid == true && state.failure == nil {
                Button { session.send(.confirm) } label: {
                    Text(Strings.reviewSolve).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .padding(Tokens.Spacing.unit * 4)
                .background(.bar)
                .accessibilityIdentifier("review.solve")
            }
        }
        .navigationTitle(Text(Strings.reviewTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(Strings.editorBack) { session.send(.leave) }.accessibilityIdentifier("review.close")
            }
            ToolbarItem(placement: .topBarTrailing) {
                if state.draft?.source != "demo" {
                    Button(Strings.reviewEdit) { session.send(.backToEntry) }.accessibilityIdentifier("review.edit")
                }
            }
        }
        .alert(Text(Strings.failureTablesHelp), isPresented: $showingHelp) {
            Button(Strings.settingsDone) {}
        } message: {
            Text(Strings.failureTablesHelptext)
        }
    }

    /// A failed solve first; otherwise the validation failure, read from the core for its
    /// positions.
    static func message(for state: SessionState, facelets: String) -> FailureMessage? {
        if let failure = state.failure { return FailureMessage.forOutcome(failure) }
        guard state.validation?.valid == false else { return nil }
        return FailureMessage.forValidation((try? RubikCore.validate(facelets)) ?? [])
            ?? FailureMessage(kind: .incomplete, highlighted: [])
    }

    private func perform(_ action: FailureMessage.Action, message: FailureMessage) {
        let session = model.session
        switch action {
        case .editEntry: session.send(.backToEntry)
        case .retry: session.send(.retry)
        case .leave: session.send(.leave)
        case .help: showingHelp = true
        case .repair:
            repairing = true
            Task {
                _ = try? await RubikCore.prepareSolver(repair: true)
                repairing = false
                session.send(.retry)
            }
        case .copyDiagnosticID:
            let state = session.state
            let id = "RS-\(state.revision)-\(state.nextRequestID - 1)-\(state.failure ?? "none")"
            UIPasteboard.general.string = id
            copiedID = id
        }
    }
}

private struct FailureCard: View {
    let message: FailureMessage
    let copiedID: String?
    let busy: Bool
    let perform: (FailureMessage.Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.unit * 3) {
            Label {
                Text(message.title).font(.title3.bold()).accessibilityIdentifier("failure.title")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Tokens.Colors.error)
                    .accessibilityHidden(true)
            }
            Text(message.body)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("failure.body")
            Button { perform(message.primary.0) } label: {
                HStack {
                    if busy { ProgressView() }
                    Text(message.primary.1)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
            .accessibilityIdentifier("failure.primary")
            if let secondary = message.secondary {
                Button { perform(secondary.0) } label: {
                    Text(secondary.1).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("failure.secondary")
            }
            if let copiedID {
                Text(Strings.failureInternalCopied(copiedID))
                    .font(.footnote)
                    .foregroundStyle(Tokens.Colors.textSecondary)
            }
        }
        .padding(Tokens.Spacing.unit * 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Colors.error.opacity(0.08), in: RoundedRectangle(cornerRadius: Tokens.Radius.large))
        .accessibilityElement(children: .contain)
    }
}
