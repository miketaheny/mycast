import Foundation

@main
@MainActor
struct AppleRoutingTests {
    static var checks = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        guard condition() else { fatalError(message) }
    }

    static func main() async throws {
        expect(
            AppleAIRoutingPolicy.selection(workload: .chat, inputBytes: 6_000, localFits: true)
                == .appleIntelligence, "Short requests remain local at the boundary")
        expect(
            AppleAIRoutingPolicy.selection(workload: .chat, inputBytes: 6_001, localFits: true)
                == .privateCloudCompute, "Long requests use PCC")
        expect(
            AppleAIRoutingPolicy.selection(workload: .textTransformation, inputBytes: 80, localFits: false)
                == .privateCloudCompute, "Exact local context failure routes to PCC")
        expect(
            AppleAIRoutingPolicy.selection(workload: .recordingNotes, inputBytes: 80, localFits: true)
                == .privateCloudCompute, "A recording job freezes PCC before excerpting")
        for selection: AIModelSelection in [.appleAutomatic, .privateCloudCompute] {
            expect(AppleAIRoutingPolicy.unavailability(for: selection, workload: .recordingNotes) != nil,
                   "Recording quality acceptance gates Automatic and explicit PCC")
            expect(AppleAIRoutingPolicy.unavailability(for: selection, workload: .chat) == nil,
                   "The recording quality gate does not disable verified PCC chat")
        }
        expect(AppleAIRoutingPolicy.unavailability(for: .appleIntelligence, workload: .recordingNotes) == nil,
               "Existing on-device recording generation stays available by explicit selection")
        let request = AIRequest(
            instructions: "123",
            messages: [
                AIMessage(role: .user, text: "1234"), AIMessage(role: .assistant, text: "56"),
                AIMessage(role: .user, text: "789")
            ])
        expect(
            AppleAIRoutingPolicy.inputBytes(request) == 12, "Count newest prompt, history and instructions")
        expect(
            !AppleAIRoutingPolicy.accepts(AIRequest(messages: [], webSearch: true)), "No hidden web search")
        expect(
            !AppleAIRoutingPolicy.accepts(
                AIRequest(messages: [
                    AIMessage(
                        role: .user, text: "",
                        images: [AIImage(data: Data([0]), mimeType: "image/png")])
                ])), "No silently dropped image")
        for selection: AIModelSelection in [.appleIntelligence, .appleAutomatic, .privateCloudCompute] {
            let data = try JSONEncoder().encode(selection)
            let decoded = try JSONDecoder().decode(AIModelSelection.self, from: data)
            expect(decoded == selection, "Apple selections round trip independently")
        }
        let old = try JSONDecoder().decode(
            AIModelSelection.self, from: Data("{\"appleIntelligence\":{}}".utf8))
        expect(old.isOnDevice && !old.isPrivateCloud, "Existing settings never become cloud")
        let suite = "mycast.apple-routing-tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AISettingsStore(
            defaults: defaults, isAppleIntelligenceAvailable: { true },
            privateCloudStatus: { .available })
        expect(settings.defaultModel == .appleIntelligence, "Upgrade keeps the local default")
        expect(!settings.privateCloudEnabled && !settings.canUsePrivateCloud, "PCC starts disabled")
        settings.privateCloudEnabled = true
        expect(!settings.canUsePrivateCloud, "Consent does not fake a successful service check")
        settings.verifyPrivateCloud(using: {})
        while settings.isVerifyingPrivateCloud { await Task.yield() }
        expect(settings.canUsePrivateCloud, "A completed check enables the selected route")
        let revision = settings.privateCloudRevision
        settings.privateCloudEnabled = false
        do {
            try settings.validatePrivateCloudAccess(revision: revision)
            fatalError("Revoked consent must reject a frozen operation")
        } catch { checks += 1 }
        expect(!settings.privateCloudVerified, "Revocation removes verification")
        settings.privateCloudEnabled = true
        let relaunched = AISettingsStore(defaults: defaults, privateCloudStatus: { .available })
        expect(
            relaunched.privateCloudEnabled && !relaunched.privateCloudVerified,
            "Consent persists, runtime verification does not")
        expect(
            AppleAIRoutingPolicy.chunkByteLimit(for: .privateCloudCompute) == 24_000
                && AppleAIRoutingPolicy.extractionOutputTokens(for: .privateCloudCompute) == 1_024
                && AppleAIRoutingPolicy.synthesisOutputTokens(for: .privateCloudCompute) == 2_048,
            "PCC note budgets preserve room for complete evidence and synthesis")
        expect(
            AppleAIRoutingPolicy.chunkByteLimit(for: .appleIntelligence) == 3_000
                && AppleAIRoutingPolicy.synthesisOutputTokens(for: .appleIntelligence) == 1_024,
            "On-device note budgets remain bounded")
        try await revocationCancelsPendingWork(settings)
        try await callerCancellationReachesWork(settings)
        try await revokedVerificationCannotRestoreAccess(settings)
        print("\(checks) passed")
    }

    static func revocationCancelsPendingWork(_ settings: AISettingsStore) async throws {
        settings.verifyPrivateCloud(using: {})
        while settings.isVerifyingPrivateCloud { await Task.yield() }
        let probe = CancellationProbe()
        let revision = settings.privateCloudRevision
        let task = Task {
            try await settings.withPrivateCloudConsent(revision: revision) {
                await probe.wait()
                try Task.checkCancellation()
            }
        }
        while !probe.started { await Task.yield() }
        settings.privateCloudEnabled = false
        do {
            try await task.value
            fatalError("Revoked work must not complete")
        } catch { checks += 1 }
        expect(probe.cancelled, "Revocation interrupts work before another provider event arrives")
        settings.privateCloudEnabled = true
    }

    static func callerCancellationReachesWork(_ settings: AISettingsStore) async throws {
        settings.verifyPrivateCloud(using: {})
        while settings.isVerifyingPrivateCloud { await Task.yield() }
        let probe = CancellationProbe()
        let revision = settings.privateCloudRevision
        let task = Task {
            try await settings.withPrivateCloudConsent(revision: revision) {
                await probe.wait()
                try Task.checkCancellation()
            }
        }
        while !probe.started { await Task.yield() }
        task.cancel()
        do {
            try await task.value
            fatalError("Caller cancellation must fail the request")
        } catch { checks += 1 }
        expect(probe.cancelled, "Stopping a generation cancels its registered provider operation")
        expect(settings.privateCloudVerified, "Stopping one request does not revoke consent")
    }

    static func revokedVerificationCannotRestoreAccess(_ settings: AISettingsStore) async throws {
        let probe = CancellationProbe()
        settings.verifyPrivateCloud { await probe.wait() }
        while !probe.started { await Task.yield() }
        settings.privateCloudEnabled = false
        while !probe.cancelled { await Task.yield() }
        await Task.yield()
        expect(!settings.privateCloudVerified, "A late successful check cannot restore revoked access")
        expect(!settings.isVerifyingPrivateCloud, "Revoked verification clears its progress state")
    }
}

@MainActor
private final class CancellationProbe {
    var started = false
    var cancelled = false

    func wait() async {
        started = true
        do { try await Task.sleep(for: .seconds(60)) } catch { cancelled = true }
    }
}
