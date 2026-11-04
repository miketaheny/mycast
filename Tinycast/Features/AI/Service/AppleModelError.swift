import Foundation
import FoundationModels

enum AppleModelError {
    static func providerError(_ error: Error) -> Error {
        if #available(macOS 27.0, *) {
            if let error = error as? PrivateCloudComputeLanguageModel.Error {
                switch error {
                case .networkFailure:
                    return AIProviderError.unavailable(
                        String(
                            localized: "Private Cloud Compute could not connect. Retry or choose On This Mac."
                        ))
                case .quotaLimitReached(let quota):
                    let status =
                        quota.resetDate.map { PrivateCloudComputeStatus.quotaReachedUntil($0) }
                        ?? .quotaReached
                    return AIProviderError.unavailable(status.message)
                case .serviceUnavailable:
                    return AIProviderError.unavailable(
                        String(localized: "Private Cloud Compute is temporarily unavailable. Retry later."))
                @unknown default: break
                }
            }
            if let error = error as? LanguageModelError {
                switch error {
                case .contextSizeExceeded:
                    return AIProviderError.contextWindowExceeded
                case .guardrailViolation, .refusal:
                    return AIProviderError.responseFailed(
                        String(localized: "Apple Intelligence declined to answer that."))
                case .unsupportedLanguageOrLocale:
                    return AIProviderError.responseFailed(
                        String(localized: "Apple Intelligence does not support this language yet."))
                case .rateLimited, .timeout:
                    return AIProviderError.unavailable(
                        String(localized: "Apple Intelligence is busy. Try again shortly."))
                default: return AIProviderError.malformedResponse
                }
            }
            if error is SystemLanguageModel.Error || error is LanguageModelSession.Error {
                return AIProviderError.unavailable(
                    String(localized: "Apple Intelligence is currently unavailable."))
            }
            if error is GeneratedContent.ParsingError { return AIProviderError.malformedResponse }
            if (error as NSError).domain == "FoundationModels.LanguageModelError" {
                return AIProviderError.unavailable(
                    String(localized: "Apple Intelligence is currently unavailable."))
            }
        }
        return error
    }
}
