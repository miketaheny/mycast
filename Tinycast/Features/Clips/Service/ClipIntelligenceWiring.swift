import Foundation

extension AppCore {
    func generateClipAnswer(_ packet: ClipEvidencePacket) async throws -> ClipGeneratedAnswer {
        guard settings.aiEnabled, siri.allows(.clips) else { throw SiriFailure.disabled }
        let consent = siriSettings.clipScopeRevision
        let cloudRevision = aiSettings.privateCloudRevision
        let selected = aiSettings.defaultModel ?? .appleIntelligence
        let selection = selected.isAppleRoute ? selected : .appleIntelligence
        let resolved = try await AIProviderFactory.resolveAppleSelection(
            selection: selection, request: ClipAnswerGenerationService.request(for: packet),
            settings: aiSettings, workload: .textTransformation)
        let result = try await ClipAnswerGenerationService.generate(packet: packet, selection: resolved) { [weak self] in
            guard let self, settings.aiEnabled, siri.allows(.clips),
                siriSettings.clipScopeRevision == consent, aiSettings.isRouteEnabled(selection.source),
                aiSettings.isRouteEnabled(resolved.source)
            else { throw SiriFailure.disabled }
            if resolved.isPrivateCloud || selection == .appleAutomatic {
                try aiSettings.validatePrivateCloudConsent(revision: cloudRevision)
            }
        }
        return result
    }
}
