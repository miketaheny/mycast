import Foundation

enum ClipEvidenceError: Error, Equatable, LocalizedError {
    case invalidBudget
    case invalidCitation
    case staleEvidence

    var errorDescription: String? {
        switch self {
        case .invalidBudget: String(localized: "Shorten the question to fit the evidence budget.")
        case .invalidCitation: String(localized: "The answer’s sources could not be verified.")
        case .staleEvidence: String(localized: "Saved clips changed; try again.")
        }
    }
}
