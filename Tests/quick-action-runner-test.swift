import AppKit

@main
@MainActor
struct QuickActionRunnerTests {
    static var checks = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        guard condition() else { fatalError(message) }
    }

    static func main() async throws {
        let complete = try await QuickActionRunner.run(
            .rewrite, selection: "Original", using: FixtureProvider(events: [.text(" Revised "), .finished]),
            instructionOverride: nil)
        expect(complete == "Revised", "Only a completed stream produces replacement text")
        do {
            _ = try await QuickActionRunner.run(
                .rewrite, selection: "Original", using: FixtureProvider(events: [.text("Partial")]),
                instructionOverride: nil)
            fatalError("An interrupted response must never replace a document")
        } catch { checks += 1 }

        var permitted = true
        var shown = ""
        do {
            _ = try await QuickActionRunner.run(
                .rewrite, selection: "Original",
                using: FixtureProvider(events: [.text("First"), .text("Late"), .finished]),
                instructionOverride: nil,
                onDelta: { delta in
                    shown += delta
                    permitted = false
                },
                validateResult: {
                    guard permitted else { throw AIProviderError.unavailable("Revoked") }
                })
            fatalError("A revoked buffered completion must not be a replacement")
        } catch { checks += 1 }
        expect(shown == "First", "Revoked consent rejects queued deltas before preview application")
        print("\(checks) passed")
    }
}

private struct FixtureProvider: AIProvider {
    let events: [AIStreamEvent]

    func stream(_ request: AIRequest) -> AIProviderStream {
        AIProviderStream { continuation in
            for event in events { continuation.yield(event) }
            continuation.finish()
        }
    }
}

enum Permissions {
    static func ensureAccessibility() -> Bool { fatalError("No permission access in this harness") }
}

@MainActor
final class TextInjector {
    func copySelection(from application: NSRunningApplication) async -> String? {
        fatalError("No shared clipboard access in this harness")
    }
}

enum AccessibilityText {
    enum Read: Equatable {
        case empty
        case text(String)
    }

    static func read(in application: NSRunningApplication) -> Read {
        fatalError("No Accessibility access in this harness")
    }
}
