import Foundation

@MainActor
final class SiriTestOperation {
    var began = false
    var canceled = false
    var commit = false
    var invalidate: (() -> Void)?
}

@MainActor
final class SiriTestIndex: SiriIndexing {
    var records: [String: SiriRecord] = [:]
    var additions = 0
    var purges: [SiriRecordKind] = []
    var pauseAdd = false
    var addStarted = false
    var resumeAdd: CheckedContinuation<Void, Never>?

    func removeAll() async throws { records = [:] }
    func purge(_ kind: SiriRecordKind) async throws {
        purges.append(kind)
        records = records.filter { $0.value.kind != kind }
    }
    func remove(_ removed: [SiriRecord]) async throws {
        for record in removed { records.removeValue(forKey: record.id) }
    }
    func add(_ added: [SiriRecord], kind: SiriRecordKind) async throws {
        guard !added.isEmpty else { return }
        if pauseAdd {
            addStarted = true
            await withCheckedContinuation { resumeAdd = $0 }
            pauseAdd = false
        }
        additions += added.count
        for record in added { records[record.id] = record }
    }
}

@main
@MainActor
struct SiriTests {
    static var passes = 0
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
        if condition() { passes += 1 } else { failures += 1; print("FAIL: \(name)") }
    }

    static func main() async throws {
        identitiesAndArguments()
        try await clipScopes()
        clipEntityIndexing()
        try await queriesAndIndexing()
        try await cancellationAndCommittedWrites()
        try await lifecycleAndCommittedCancellation()
        try await shutdownDuringRevocation()
        try await shutdownWaitsForOperations()
        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func clipEntityIndexing() {
        var record = SiriRecord(id: "one", kind: .clip, title: "Reference", text: String(repeating: "x", count: 20_000))
        record.keywords = ["research"]
        record.clipMetadata = SiriClipMetadata(
            collection: "Research", coverage: "Saved text", sourceURL: nil, kind: "text", indexBody: false)
        let metadataOnly = SiriClipEntity(record: record, scope: "test")
        expect(metadataOnly.attributeSet.textContent == "", "clip bodies are absent from metadata-only index")
        expect(metadataOnly.attributeSet.keywords == ["research"], "metadata index retains clip tags")
        expect(metadataOnly.collection == "Research", "entity carries collection identity")
        expect(metadataOnly.coverage == "Saved text", "entity carries explicit coverage")
        record.clipMetadata = SiriClipMetadata(
            collection: "Research", coverage: "Saved text", sourceURL: nil, kind: "text", indexBody: true)
        let discovery = SiriClipEntity(record: record, scope: "test", indexContent: true)
        expect(discovery.attributeSet.textContent?.count == 16_000, "opt-in body indexing is bounded")
        let result = SiriClipEntity(record: record, scope: "test")
        expect(result.attributeSet.textContent == "", "ordinary entity results do not silently carry bodies")
    }

    static func clipScopes() async throws {
        let suite = "mycast.siri-clips-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SiriSettingsStore(defaults: defaults)
        expect(!settings.indexClipBody && !settings.shareAllClipCollections && settings.clipCollections.isEmpty,
               "clip scope and body indexing default closed")
        settings.enabled = true
        settings.shareClips = true
        expect(!settings.allowsClip(collection: "Research"), "category consent alone exposes no collection")
        settings.setClipCollection("Research", shared: true)
        expect(settings.allowsClip(collection: "Research"), "selected collection allowed")
        expect(!settings.allowsClip(collection: "research"), "collection identity is exact")
        expect(!settings.allowsClip(collection: ""), "unfiled clips require their own selection")
        settings.setClipCollection("", shared: true)
        expect(settings.allowsClip(collection: ""), "unfiled selection works")
        let reloaded = SiriSettingsStore(defaults: defaults)
        expect(reloaded.clipCollections == settings.clipCollections, "collection consent persists locally")
        let revision = settings.clipScopeRevision
        settings.shareClips = false
        settings.shareClips = true
        expect(settings.clipScopeRevision > revision, "disable and reenable invalidate in-flight clip work")
        settings.shareAllClipCollections = true
        expect(settings.allowsClip(collection: "Other"), "all collections requires explicit opt-in")
        settings.shareAllClipCollections = false
        let record = SiriRecord(id: "scoped", kind: .clip, title: "Scoped")
        let index = SiriTestIndex()
        let state = SiriTestOperation()
        let siri = SiriCoordinator(settings: settings, bundleIdentifier: suite, records: { kind in
            kind == .clip && settings.allowsClip(collection: "Research") ? [record] : []
        }, perform: { _ in
            state.began = true
            do { try await Task.sleep(for: .seconds(30)) } catch { state.canceled = true; throw error }
            return SiriActionResult(message: "unexpected")
        }, featureEnabled: { _ in true }, index: index)
        siri.start()
        defer { siri.stop() }
        await siri.waitForIndex()
        expect(index.records[record.id] != nil, "selected clip is indexed")
        let operation = Task {
            try await siri.perform(.open(kind: .clip, id: record.scopedID(bundleIdentifier: suite)))
        }
        while !state.began { await Task.yield() }
        settings.setClipCollection("Research", shared: false)
        do {
            _ = try await operation.value
            expect(false, "scope change cancels pending clip operation")
        } catch {
            expect(state.canceled, "scope change cancels pending clip operation")
        }
        await siri.waitForIndex()
        expect(index.records.isEmpty, "scope removal purges previously indexed clips")
        let records = try await siri.records(kind: .clip, identifiers: [record.scopedID(bundleIdentifier: suite)])
        expect(records.isEmpty, "stale clip identity cannot escape narrowed scope")
    }

    static func identitiesAndArguments() {
        let note = SiriRecord(id: "folder:name/é.md", kind: .note, title: "Café", text: "Meeting agenda")
        let scoped = note.scopedID(bundleIdentifier: "test.dev")
        expect(SiriRecord.rawID(scoped, kind: .note, bundleIdentifier: "test.dev") == note.id, "opaque ID round trip")
        expect(SiriRecord.rawID(scoped, kind: .clip, bundleIdentifier: "test.dev") == nil, "kind cannot cross-resolve")
        expect(SiriRecord.rawID(scoped, kind: .note, bundleIdentifier: "test.release") == nil, "channel isolation")
        expect(SiriRecord.rawID("test.dev:note:invalid", kind: .note, bundleIdentifier: "test.dev") == nil, "invalid ID refused")
        expect(note.matches("CAFE agenda"), "queries match all terms across title and body")
        expect(!note.matches("agenda absent"), "unmatched term excludes result")
        expect((try? SiriArgumentPolicy.arguments(names: ["Search"], values: ["a&b"])) == ["Search": "a&b"],
               "argument value remains literal until template expansion")
        expect((try? SiriArgumentPolicy.arguments(names: ["a"], values: [])) == nil, "missing argument values refused")
        expect((try? SiriArgumentPolicy.arguments(names: ["a", " a "], values: ["1", "2"])) == nil,
               "duplicate argument names refused")
        expect((try? SiriArgumentPolicy.arguments(names: [" "], values: ["1"])) == nil, "empty argument name refused")
    }

    static func queriesAndIndexing() async throws {
        let suite = "mycast.siri-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SiriSettingsStore(defaults: defaults)
        let index = SiriTestIndex()
        var snapshot = [SiriRecord(id: "one", kind: .note, title: "One", text: "private phrase")]
        var reads = 0
        let siri = SiriCoordinator(
            settings: settings, bundleIdentifier: suite,
            records: { kind in reads += 1; return snapshot.filter { $0.kind == kind } },
            perform: { _ in SiriActionResult(message: "done") }, featureEnabled: { _ in true }, index: index)
        defer { siri.stop() }
        siri.start()
        await siri.waitForIndex()
        expect(!settings.enabled && !settings.shareNotes && !settings.shareClips && !settings.shareRecordings,
               "all permissions default off")
        expect(reads == 0, "disabled integration does not read authored content")
        do {
            _ = try await siri.records(kind: .note)
            expect(false, "disabled query refused")
        } catch SiriFailure.disabled {
            expect(true, "disabled query refused")
        }
        settings.enabled = true
        settings.shareNotes = true
        await siri.waitForIndex()
        expect(index.records["one"]?.text == "private phrase", "explicit category consent indexes authored text")
        let results = try await siri.records(kind: .note, matching: "private")
        expect(results.count == 1, "body search finds the correct authored record")
        let scoped = snapshot[0].scopedID(bundleIdentifier: suite)
        let resolved = try await siri.records(kind: .note, identifiers: [scoped])
        expect(resolved.count == 1, "scoped ID resolves")
        let additions = index.additions
        siri.refreshIndex()
        await siri.waitForIndex()
        expect(index.additions == additions, "unchanged records are not reindexed")
        snapshot[0].text = "changed"
        siri.refreshIndex()
        await siri.waitForIndex()
        expect(index.records["one"]?.text == "changed", "changed content replaces old indexed content")
        snapshot = []
        siri.refreshIndex()
        await siri.waitForIndex()
        expect(index.records.isEmpty, "deleted records are removed from index")
        index.records["unknown"] = SiriRecord(id: "unknown", kind: .note, title: "Not in memory")
        settings.shareNotes = false
        await siri.waitForIndex()
        expect(index.records.isEmpty, "revocation purges index entries absent from memory")
        snapshot = [SiriRecord(id: "late", kind: .note, title: "Late result")]
        index.pauseAdd = true
        settings.shareNotes = true
        while !index.addStarted { await Task.yield() }
        settings.shareNotes = false
        index.resumeAdd?.resume()
        await siri.waitForIndex()
        expect(index.records.isEmpty, "a write completing after revocation is purged")
        expect(index.purges.contains(.clip) && index.purges.contains(.recording), "unshared categories purged independently")
    }

    static func cancellationAndCommittedWrites() async throws {
        let suite = "mycast.siri-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SiriSettingsStore(defaults: defaults)
        settings.enabled = true
        settings.shareNotes = true
        let index = SiriTestIndex()
        let state = SiriTestOperation()
        let siri = SiriCoordinator(settings: settings, bundleIdentifier: suite, records: { _ in [] }, perform: { _ in
            if state.commit {
                state.invalidate?()
                return SiriActionResult(message: "created", didCommit: true)
            }
            state.began = true
            do { try await Task.sleep(for: .seconds(30)) } catch { state.canceled = true; throw error }
            return SiriActionResult(message: "unexpected")
        }, featureEnabled: { _ in true }, index: index)
        state.invalidate = { [weak siri] in siri?.invalidate() }
        defer { siri.stop() }
        siri.start()
        await siri.waitForIndex()
        let operation = Task { try await siri.perform(.createNote(title: "", text: "test")) }
        while !state.began { await Task.yield() }
        settings.shareNotes = false
        do {
            _ = try await operation.value
            expect(false, "revocation cancels operation")
        } catch {
            expect(state.canceled, "revocation cancels the owned operation")
        }
        settings.shareNotes = true
        await siri.waitForIndex()
        state.commit = true
        let result = try await siri.perform(.createNote(title: "", text: "test"))
        expect(result.didCommit, "content invalidation does not reject a committed mutation")
        await siri.waitForIndex()
    }

    static func lifecycleAndCommittedCancellation() async throws {
        let suite = "mycast.siri-lifecycle-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SiriSettingsStore(defaults: defaults)
        settings.enabled = true
        settings.shareNotes = true
        var began = false
        var finish: CheckedContinuation<Void, Never>?
        let record = SiriRecord(id: "created", kind: .note, title: "Private title", text: "Private text")
        let siri = SiriCoordinator(settings: settings, bundleIdentifier: suite, records: { _ in [] }, perform: { _ in
            began = true
            await withCheckedContinuation { finish = $0 }
            return SiriActionResult(message: "created", record: record, text: record.text, didCommit: true)
        }, featureEnabled: { _ in true }, index: SiriTestIndex())
        expect(!siri.allows(.notes), "not-started coordinator cannot expose content")
        siri.start()
        await siri.waitForIndex()
        let operation = Task { try await siri.perform(.createNote(title: "", text: "test")) }
        while !began { await Task.yield() }
        operation.cancel()
        finish?.resume()
        let result = try await operation.value
        expect(result.didCommit, "caller cancellation still acknowledges a committed write")
        expect(result.record == nil && result.text == nil, "cancelled completion omits private output")
        siri.stop()
        expect(!siri.allows(.notes), "stopped coordinator cannot expose content")
        do {
            _ = try await siri.records(kind: .note)
            expect(false, "stopped query refused")
        } catch SiriFailure.disabled {
            expect(true, "stopped query refused")
        }
        do {
            _ = try await siri.perform(.createNote(title: "", text: "test"))
            expect(false, "stopped mutation refused")
        } catch SiriFailure.disabled {
            expect(true, "stopped mutation refused")
        }
    }

    static func shutdownDuringRevocation() async throws {
        let suite = "mycast.siri-stop-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SiriSettingsStore(defaults: defaults)
        let index = SiriTestIndex()
        let note = SiriRecord(id: "late", kind: .note, title: "Private", text: "private content")
        let siri = SiriCoordinator(settings: settings, bundleIdentifier: suite, records: { kind in
            kind == .note ? [note] : []
        }, perform: { _ in SiriActionResult(message: "done") }, featureEnabled: { _ in true }, index: index)
        siri.start()
        await siri.waitForIndex()
        index.pauseAdd = true
        settings.enabled = true
        settings.shareNotes = true
        while !index.addStarted { await Task.yield() }
        settings.shareNotes = false
        siri.stop()
        index.resumeAdd?.resume()
        await siri.waitForIndex()
        expect(index.records.isEmpty, "shutdown finishes purging a late write after revocation")
    }

    static func shutdownWaitsForOperations() async throws {
        let suite = "mycast.siri-drain-test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SiriSettingsStore(defaults: defaults)
        settings.enabled = true
        settings.shareRecordings = true
        var finish: CheckedContinuation<Void, Never>?
        var drained = false
        let siri = SiriCoordinator(settings: settings, bundleIdentifier: suite, records: { _ in [] }, perform: { _ in
            await withCheckedContinuation { finish = $0 }
            throw CancellationError()
        }, featureEnabled: { _ in true }, index: SiriTestIndex())
        siri.start()
        let operation = Task { try await siri.perform(.startRecording) }
        while finish == nil { await Task.yield() }
        siri.stop()
        let shutdown = Task { await siri.waitForOperations(); drained = true }
        await Task.yield()
        expect(!drained, "shutdown waits for owned capture cleanup")
        finish?.resume()
        await shutdown.value
        _ = await operation.result
        expect(drained, "shutdown completes after the owned operation exits")
        await siri.waitForIndex()
    }
}
