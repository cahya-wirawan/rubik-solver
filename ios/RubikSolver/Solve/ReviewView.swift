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
    @State private var assistant: UnsolvableHelp?
    @State private var chosenFace: FaceLetter?

    var body: some View {
        let session = model.session
        let state = session.state
        let facelets = state.draft?.facelets ?? ""
        let message = Self.message(for: state, facelets: facelets)
        let scanned = state.draft?.source == "scan" ? model.scan.result : nil
        let uncertain = Self.uncertain(scanned, facelets: facelets)
        ScrollView {
            VStack(spacing: Tokens.Spacing.unit * 5) {
                CubeNetView(facelets: facelets, stickerSize: 22, highlighted: message?.highlighted ?? [],
                            uncertain: uncertain, faceHint: Strings.reviewFaceHint,
                            onSelectFace: scanned == nil ? nil : { chosenFace = $0 })
                    .accessibilityIdentifier("review.net")
                    .confirmationDialog(Text(chosenFace?.faceName ?? Strings.faceF), isPresented: Binding(
                        get: { chosenFace != nil }, set: { if !$0 { chosenFace = nil } }), titleVisibility: .visible) {
                        if let face = chosenFace {
                            Button(Strings.reviewFaceRescan) { model.rescanFace(face) }
                                .accessibilityIdentifier("review.face.rescan")
                            Button(Strings.reviewFaceEdit) { model.editScanByHand() }
                                .accessibilityIdentifier("review.face.edit")
                        }
                    }
                if !uncertain.isEmpty {
                    Label { Text(Strings.reviewUncertain) } icon: { Image(systemName: "questionmark.circle.fill") }
                        .foregroundStyle(Tokens.Colors.textPrimary)
                        .accessibilityIdentifier("review.uncertain")
                }
                if let message {
                    FailureCard(message: message, copiedID: copiedID, busy: repairing) { perform($0, message: message) }
                    if let suggestions = Self.suggestions(for: state, facelets: facelets,
                                                          confidence: scanned?.confidence) {
                        GuidedFixList(facelets: facelets, suggestions: suggestions) { apply($0) }
                    }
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
                .prominentButton()
                .padding(Tokens.Spacing.unit * 4)
                .background(.bar)
                .accessibilityIdentifier("review.solve")
            }
        }
        .onChange(of: state.validation?.valid) { _, valid in
            if valid == false { Feedback.play(.failure) }
        }
        .navigationTitle(Text(Strings.reviewTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(Strings.editorBack) { session.send(.leave) }.accessibilityIdentifier("review.close")
            }
            ToolbarItem(placement: .topBarTrailing) {
                if state.draft?.source == "scan" {
                    Button(Strings.reviewEdit) { model.editScanByHand() }.accessibilityIdentifier("review.edit")
                } else if state.draft?.source != "demo" {
                    Button(Strings.reviewEdit) { session.send(.backToEntry) }.accessibilityIdentifier("review.edit")
                }
            }
        }
        .sheet(item: $assistant) { help in
            UnsolvableAssistantView(facelets: facelets, help: help) { corrected in
                session.send(.edit(facelets: corrected))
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

    /// Guided fixes for an invalid entry (TDD §7.2); nil when there is nothing to show, e.g.
    /// after a solve failure or when no small edit makes the cube legal.
    static func suggestions(for state: SessionState, facelets: String, confidence: [Float]? = nil) -> FixSuggestions? {
        guard state.failure == nil, state.validation?.valid == false,
              let suggestions = try? RubikCore.suggestFixes(facelets, confidence: confidence),
              suggestions.candidateCount > 0
        else { return nil }
        return suggestions
    }

    /// Stickers the scan left unresolved that still have the scanned colour; an edited sticker
    /// is the user's choice and no longer marked (TDD §7.1 step 4).
    static func uncertain(_ scan: ScanModel.Result?, facelets: String) -> Set<Int> {
        guard let scan, scan.facelets.count == 54, facelets.count == 54 else { return [] }
        let now = Array(facelets), scanned = Array(scan.facelets)
        return Set(scan.unresolved.filter { now[$0] == scanned[$0] })
    }

    private func apply(_ fix: GuidedFix) {
        model.session.send(.edit(facelets: fix.facelets))
        AccessibilityNotification.Announcement(String(localized: Strings.fixApplied)).post()
    }

    private func perform(_ action: FailureMessage.Action, message: FailureMessage) {
        let session = model.session
        switch action {
        case .editEntry: session.send(.backToEntry)
        case .retry: session.send(.retry)
        case .leave: session.send(.leave)
        case .help: showingHelp = true
        case .physicalFix:
            if let facelets = session.state.draft?.facelets,
               let help = try? RubikCore.explainUnsolvable(facelets), !help.corrections.isEmpty {
                assistant = help
            }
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
            .prominentButton()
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

extension UnsolvableHelp: @retroactive Identifiable {
    public var id: String { correctedFacelets ?? "" }
}
