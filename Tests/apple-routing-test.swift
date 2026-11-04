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
        print("\(checks) passed")
    }
}
