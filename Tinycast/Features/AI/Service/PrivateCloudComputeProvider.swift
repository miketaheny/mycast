import Foundation
import FoundationModels
import Security

struct PrivateCloudComputeProvider: AIProvider {
    private let settings: AISettingsStore?
    private let consentRevision: Int
    private let onResolvedRoute: AppleAIRoutePresentation?

    init(
        settings: AISettingsStore, consentRevision: Int,
        onResolvedRoute: AppleAIRoutePresentation? = nil
    ) {
        self.settings = settings
        self.consentRevision = consentRevision
        self.onResolvedRoute = onResolvedRoute
    }

    private init() {
        settings = nil
        consentRevision = 0
        onResolvedRoute = nil
    }

    static func status() -> PrivateCloudComputeStatus {
        guard #available(macOS 27.0, *) else { return .requiresSystemUpdate }
        guard isProvisioned else { return .notProvisioned }
        let model = PrivateCloudComputeLanguageModel()
        switch model.availability {
        case .available:
            let quota = model.quotaUsage
            guard quota.isLimitReached else { return .available }
            return quota.resetDate.map { .quotaReachedUntil($0) } ?? .quotaReached
        case .unavailable(.deviceNotEligible): return .deviceNotEligible
        case .unavailable(.systemNotReady): return .systemNotReady
        @unknown default: return .systemNotReady
        }
    }

    private static var isProvisioned: Bool {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCheckValidity(code, [], nil) == errSecSuccess
        else { return false }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            return false
        }
        var information: CFDictionary?
        guard
            SecCodeCopySigningInformation(
                staticCode, SecCSFlags(rawValue: kSecCSSigningInformation),
                &information) == errSecSuccess,
            let values = information as? [String: Any],
            values[kSecCodeInfoTeamIdentifier as String] as? String != nil,
            let entitlements = values[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        else { return false }
        return entitlements["com.apple.developer.private-cloud-compute"] as? Bool == true
    }

    func stream(_ request: AIRequest) -> AIProviderStream {
        AIProviderStream { continuation in
            let task = Task.detached {
                do {
                    guard #available(macOS 27.0, *) else {
                        throw AIProviderError.unavailable(
                            PrivateCloudComputeStatus.requiresSystemUpdate.message)
                    }
                    if let settings {
                        try await settings.validatePrivateCloudConsent(revision: consentRevision)
                    }
                    let status = Self.status()
                    guard status.isAvailable else { throw AIProviderError.unavailable(status.message) }
                    guard AppleAIRoutingPolicy.accepts(request) else {
                        throw AIProviderError.unavailable(
                            String(
                                localized:
                                    "This Apple AI route accepts text only, without tools or web search."))
                    }
                    guard AppleAIRoutingPolicy.inputBytes(request) <= AppleAIRoutingPolicy.requestByteLimit
                    else {
                        throw AIProviderError.responseFailed(
                            String(localized: "This request is too long. Shorten it or start a new chat."))
                    }
                    let operation: @Sendable () async throws -> Void = {
                        try await onResolvedRoute?(.privateCloudCompute)
                        try Task.checkCancellation()
                        if let settings {
                            try await settings.validatePrivateCloudConsent(revision: consentRevision)
                        }
                        let turn = AppleIntelligenceProvider.turn(for: request)
                        guard let prompt = turn.prompt else { throw AIProviderError.malformedResponse }
                        let model = PrivateCloudComputeLanguageModel()
                        let contextSize = try await model.contextSize
                        try Task.checkCancellation()
                        if let settings {
                            try await settings.validatePrivateCloudConsent(revision: consentRevision)
                        }
                        let session = LanguageModelSession(model: model, transcript: turn.transcript)
                        let limit = min(request.maxOutputTokens, AIRequest.defaultMaxOutputTokens)
                        continuation.yield(
                            .usage(
                                AIUsage(
                                    resolvedModel: .privateCloudCompute,
                                    contextWindow: contextSize)))
                        var delta = AppleIntelligenceDelta()
                        for try await snapshot in session.streamResponse(
                            to: prompt, options: GenerationOptions(maximumResponseTokens: limit))
                        {
                            try Task.checkCancellation()
                            if let settings {
                                try await settings.validatePrivateCloudConsent(revision: consentRevision)
                            }
                            let text = delta.delta(from: snapshot.content)
                            if !text.isEmpty { continuation.yield(.text(text)) }
                        }
                        try Task.checkCancellation()
                        if let settings {
                            try await settings.validatePrivateCloudConsent(revision: consentRevision)
                        }
                        continuation.yield(.finished)
                    }
                    if let settings {
                        try await settings.withPrivateCloudConsent(
                            revision: consentRevision, operation: operation)
                    } else {
                        try await operation()
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: AppleModelError.providerError(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func verifyAccess() async throws {
        let provider = PrivateCloudComputeProvider()
        var result = ""
        var finished = false
        for try await event in provider.stream(
            AIRequest(
                messages: [AIMessage(role: .user, text: "Reply with the word Ready.")], maxOutputTokens: 32))
        {
            try Task.checkCancellation()
            if case .text(let text) = event { result += text }
            if case .finished = event { finished = true }
        }
        guard finished, !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIProviderError.malformedResponse
        }
    }
}
