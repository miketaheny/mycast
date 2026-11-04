import Foundation

enum ClipEvidenceError: Error, Equatable {
    case invalidBudget
    case invalidCitation
    case staleEvidence
    case invalidProposal
}
