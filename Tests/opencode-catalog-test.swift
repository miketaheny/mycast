import Foundation

@main
struct OpenCodeCatalogTest {
    nonisolated(unsafe) static var failures = 0

    static func check(_ name: String, _ condition: Bool) {
        if !condition {
            failures += 1
            print("FAIL: \(name)")
        }
    }

    static func main() async throws {
        let scratch = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "opencode-catalog-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let executable = scratch.appending(path: "bin/opencode")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: "Tests/ai-fixtures/opencode-server-stub.js"), to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let report = scratch.appending(path: "report.txt")

        func models(_ mode: String, timeout: Duration = .seconds(30)) async throws -> [InstalledAIModel] {
            try? FileManager.default.removeItem(at: report)
            var environment = ProcessInfo.processInfo.environment
            environment["TC_OPENCODE_STUB_MODE"] = mode
            environment["TC_OPENCODE_STUB_REPORT"] = report.path
            return try await OpenCodeCatalogService.models(
                executable: executable, workspace: scratch.appending(path: "workspace"),
                environment: environment, timeout: timeout)
        }

        func reportReaches(_ state: String) async -> Bool {
            let deadline = ContinuousClock.now + .seconds(10)
            while ContinuousClock.now < deadline {
                if (try? String(contentsOf: report, encoding: .utf8)) == state { return true }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return false
        }

        let ready = try await models("ready")
        check("models are read once the plugins have loaded", ready.map(\.id) == ["zai/glm-4.6"])
        check("a finished read stops the server", await reportReaches("stopped"))

        let signedOut = try await models("signedOut")
        check("no models after the plugins load reads as signed out", signedOut.isEmpty)

        do {
            _ = try await models("exits")
            check("a server that cannot start fails rather than reading as signed out", false)
        } catch {}

        do {
            _ = try await models("stuck", timeout: .seconds(1))
            check("plugins that never load time out", false)
        } catch {
            check("plugins that never load time out", (error as? URLError)?.code == .timedOut)
        }

        let read = Task { try await models("stuck") }
        check("a stuck server is polled", await reportReaches("polled"))
        read.cancel()
        _ = try? await read.value
        check("cancelling the read stops the server", await reportReaches("stopped"))

        guard failures == 0 else {
            print("\(failures) tests failed")
            exit(1)
        }
    }
}
