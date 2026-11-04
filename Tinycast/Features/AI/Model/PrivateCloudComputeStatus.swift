import Foundation

enum PrivateCloudComputeStatus: Equatable, Sendable {
    case available
    case requiresSystemUpdate
    case notProvisioned
    case deviceNotEligible
    case systemNotReady
    case quotaReached
    case quotaReachedUntil(Date)

    var isAvailable: Bool { self == .available }

    var isQuotaReached: Bool {
        switch self {
        case .quotaReached, .quotaReachedUntil: true
        default: false
        }
    }

    var message: String {
        switch self {
        case .available:
            String(localized: "Private Cloud Compute is available.")
        case .requiresSystemUpdate:
            String(localized: "Private Cloud Compute requires macOS 27 or later.")
        case .notProvisioned:
            String(
                localized: "This build needs an Apple development profile with Private Cloud Compute access.")
        case .deviceNotEligible:
            String(localized: "This Mac does not support Private Cloud Compute.")
        case .systemNotReady:
            String(
                localized: "Private Cloud Compute is not ready. Check Apple Intelligence in System Settings.")
        case .quotaReached:
            String(localized: "Private Cloud Compute has reached its usage limit. Try again after it resets.")
        case .quotaReachedUntil(let date):
            String(
                localized: "Private Cloud Compute has reached its usage limit. It resets \(date.formatted())."
            )
        }
    }
}
