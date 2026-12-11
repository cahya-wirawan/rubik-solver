import Foundation
import RubikCore

/// Maps a structured core result to the TDD §2.4 title, explanation and actions. Release 1
/// rows only: camera and Bluetooth rows arrive with their features. Guided fixes (§7.2) are
/// listed under the message by `ReviewView`.
struct FailureMessage: Equatable {
    enum Kind: Equatable {
        case count(FaceLetter)
        case incomplete
        case piece
        case unsolvable
        case budget
        case tables
        case internalError
    }

    enum Action: Equatable {
        case editEntry, retry, leave, repair, help, copyDiagnosticID
        /// Open the unsolvable-cube assistant (TDD §7.2): the entry is right, the cube is not.
        case physicalFix
    }

    let kind: Kind
    /// Facelets to highlight in the net.
    let highlighted: Set<Int>

    /// The first failure step the core reported decides the message (TDD §6 order).
    static func forValidation(_ failures: [ValidationFailure]) -> FailureMessage? {
        guard let first = failures.first else { return nil }
        let positions = Set(failures.flatMap(\.positions))
        switch first.kind {
        case .colorCount:
            let over = failures.first { $0.kind == .colorCount && $0.count > 9 } ?? first
            let face = over.symbol.flatMap(FaceLetter.init(rawValue:)) ?? .u
            return FailureMessage(kind: .count(face), highlighted: Set(over.positions))
        case .wrongLength, .unknownSticker, .wrongCenter:
            return FailureMessage(kind: .incomplete, highlighted: positions)
        case .unknownPiece, .duplicatePiece:
            return FailureMessage(kind: .piece, highlighted: positions)
        case .edgeFlip, .cornerTwist, .parity:
            return FailureMessage(kind: .unsolvable, highlighted: [])
        case .unrecognized:
            return FailureMessage(kind: .unsolvable, highlighted: positions)
        }
    }

    /// A failed solve (session `failure`); nil for outcomes that are not failures.
    static func forOutcome(_ outcome: String) -> FailureMessage? {
        switch outcome {
        case "budget_exhausted": return FailureMessage(kind: .budget, highlighted: [])
        case "tables_unavailable": return FailureMessage(kind: .tables, highlighted: [])
        case "ok", "cancelled": return nil
        default: return FailureMessage(kind: .internalError, highlighted: [])  // internal_error, invalid_state, unknown
        }
    }

    var title: LocalizedStringResource {
        switch kind {
        case .count(let face): return Strings.failureCountTitle(String(localized: face.colorName))
        case .incomplete: return Strings.failureIncompleteTitle
        case .piece: return Strings.failurePieceTitle
        case .unsolvable: return Strings.failureUnsolvableTitle
        case .budget: return Strings.failureBudgetTitle
        case .tables: return Strings.failureTablesTitle
        case .internalError: return Strings.failureInternalTitle
        }
    }

    var body: LocalizedStringResource {
        switch kind {
        case .count(let face): return Strings.failureCountBody(String(localized: face.colorName))
        case .incomplete: return Strings.failureIncompleteBody
        case .piece: return Strings.failurePieceBody
        case .unsolvable: return Strings.failureUnsolvableBody
        case .budget: return Strings.failureBudgetBody
        case .tables: return Strings.failureTablesBody
        case .internalError: return Strings.failureInternalBody
        }
    }

    var primary: (Action, LocalizedStringResource) {
        switch kind {
        case .count: return (.editEntry, Strings.failureCountAction)
        case .incomplete: return (.editEntry, Strings.reviewEdit)
        case .piece: return (.editEntry, Strings.failurePieceAction)
        case .unsolvable: return (.editEntry, Strings.failureUnsolvableAction)
        case .budget: return (.retry, Strings.failureBudgetAction)
        case .tables: return (.repair, Strings.failureTablesAction)
        case .internalError: return (.retry, Strings.failureInternalAction)
        }
    }

    var secondary: (Action, LocalizedStringResource)? {
        switch kind {
        case .budget: return (.leave, Strings.failureBudgetCancel)
        case .tables: return (.help, Strings.failureTablesHelp)
        case .internalError: return (.copyDiagnosticID, Strings.failureInternalCopy)
        case .unsolvable: return (.physicalFix, Strings.failureUnsolvableReally)
        default: return nil
        }
    }
}
