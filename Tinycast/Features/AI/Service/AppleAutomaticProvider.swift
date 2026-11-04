import Foundation
import FoundationModels

struct AppleAutomaticProvider: AIProvider {
    let settings: AISettingsStore
    let guardrails: SystemLanguageModel.Guardrails
    var workload: AppleAIWorkload = .chat
    var onResolvedRoute: AppleAIRoutePresentation?

    func stream(_ request: AIRequest) -> AIProviderStream {
        AIProviderStream { continuation in
            let task = Task.detached {
                do {
                    let revision = await settings.privateCloudRevision
                    try await settings.withPrivateCloudConsent(revision: revision) {
                        let selection = try await AIProviderFactory.resolveAppleSelection(
                            selection: .appleAutomatic, request: request, settings: settings,
                            workload: workload)
                        try Task.checkCancellation()
                        try await settings.validatePrivateCloudConsent(revision: revision)
                        try await onResolvedRoute?(
                            selection.isPrivateCloud ? .privateCloudCompute : .appleIntelligence)
                        try Task.checkCancellation()
                        try await settings.validatePrivateCloudConsent(revision: revision)
                        let provider: any AIProvider
                        if selection == .privateCloudCompute {
                            provider = PrivateCloudComputeProvider(
                                settings: settings, consentRevision: revision)
                        } else {
                            provider = AppleIntelligenceProvider(guardrails: guardrails)
                        }
                        let prepared = AIRequest(
                            instructions: workload == .chat && selection.isOnDevice
                                ? nil : request.instructions,
                            messages: workload == .chat && selection.isPrivateCloud
                                ? Self.boundedMessages(for: request) : request.messages,
                            maxOutputTokens: selection.isOnDevice
                                ? min(request.maxOutputTokens, AppleAIRoutingPolicy.localOutputTokens)
                                : request.maxOutputTokens,
                            webSearch: false, tools: [], conversationID: request.conversationID)
                        for try await event in provider.stream(prepared) {
                            try Task.checkCancellation()
                            try await settings.validatePrivateCloudConsent(revision: revision)
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func boundedMessages(for request: AIRequest) -> [AIMessage] {
        let newest = request.messages.last { $0.role == .user }?.text.utf8.count ?? 0
        let overhead = newest + (request.instructions?.utf8.count ?? 0)
        return ChatSession.boundedContext(
            request.messages, textBudget: max(0, AppleAIRoutingPolicy.requestByteLimit - overhead))
    }
}

extension AIProviderFactory {
    static func resolveAppleSelection(
        selection: AIModelSelection, request: AIRequest, settings: AISettingsStore,
        workload: AppleAIWorkload
    ) async throws -> AIModelSelection {
        if let message = AppleAIRoutingPolicy.unavailability(for: selection, workload: workload) {
            throw AIProviderError.unavailable(message)
        }
        guard selection == .appleAutomatic else { return selection }
        try settings.validatePrivateCloudConsent()
        guard settings.isRouteEnabled(.appleAutomatic), AppleAIRoutingPolicy.accepts(request) else {
            throw AIProviderError.unavailable(
                String(
                    localized:
                        "Automatic Apple Intelligence is disabled or this request needs another provider."))
        }
        let revision = settings.privateCloudRevision
        let bytes = AppleAIRoutingPolicy.inputBytes(request)
        var fits = false
        if workload != .recordingNotes, bytes <= AppleAIRoutingPolicy.localByteLimit,
            settings.isRouteEnabled(.appleIntelligence), settings.isAppleIntelligenceAvailable(),
            #available(macOS 26.4, *)
        {
            let model = SystemLanguageModel.default
            let turn = AppleIntelligenceProvider.turn(for: request)
            if let prompt = turn.prompt {
                let promptCount = try await model.tokenCount(for: prompt)
                let historyCount = try await model.tokenCount(for: Array(turn.transcript))
                fits =
                    promptCount + historyCount + AppleAIRoutingPolicy.localOutputTokens
                    + AppleAIRoutingPolicy.tokenReserve <= model.contextSize
            }
        }
        try Task.checkCancellation()
        try settings.validatePrivateCloudConsent(revision: revision)
        let resolved = AppleAIRoutingPolicy.selection(workload: workload, inputBytes: bytes, localFits: fits)
        guard settings.isRouteEnabled(resolved.source) else {
            throw AIProviderError.unavailable(
                String(localized: "The required Apple AI route is disabled in Settings."))
        }
        if resolved == .privateCloudCompute { try settings.validatePrivateCloudAccess(revision: revision) }
        return resolved
    }
}
