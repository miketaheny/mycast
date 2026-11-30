import CoreGraphics
import Foundation

@main
@MainActor
struct WindowPlacementTests {
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func configuration(_ uuid: String, scale: CGFloat = 2, x: CGFloat = 0) -> WindowPlacementConfiguration {
        WindowPlacementConfiguration(displays: [
            .init(uuid: uuid, frame: CGRect(x: x, y: 0, width: 1920, height: 1080),
                  scale: scale, rotation: 0, mirroredTo: nil)
        ])
    }

    static func record(_ uuid: String, identity: String? = "AXTitle:Editor") -> WindowPlacementMemory.Record {
        WindowPlacementMemory.Record(
            id: UUID(), identity: identity,
            entry: WindowLayoutEntry(
                bundleID: "test.editor", display: WindowLayoutDisplay(uuid: uuid, name: uuid),
                widthFraction: 0.5, heightFraction: 0.75))
    }

    static func main() throws {
        let desk = configuration("desk")
        let laptop = configuration("laptop")
        var memory = WindowPlacementMemory()
        let editor = record("desk")
        memory.remember(editor, in: desk)
        let laptopEditor = record("laptop")
        memory.remember(laptopEditor, in: laptop)
        expect(match(memory, in: desk)?.id == editor.id, "undocking preserves the desk placement")
        expect(match(memory, in: laptop)?.id == laptopEditor.id, "laptop has its own placement")
        expect(match(memory, in: configuration("desk", scale: 1)) == nil, "scaling selects a different profile")
        expect(match(memory, in: configuration("desk", x: 1920)) == nil, "arrangement selects a different profile")

        var rotated = desk.displays[0]
        rotated.rotation = 90
        expect(desk != WindowPlacementConfiguration(displays: [rotated]), "rotation selects a different profile")
        var mirrored = desk.displays[0]
        mirrored.mirroredTo = "laptop"
        expect(desk != WindowPlacementConfiguration(displays: [mirrored]), "mirroring selects a different profile")
        let pair = WindowPlacementConfiguration(displays: desk.displays + laptop.displays)
        let reversed = WindowPlacementConfiguration(displays: laptop.displays + desk.displays)
        expect(pair == reversed, "display enumeration order does not affect identity")
        expect(match(memory, in: pair) == nil, "adding a display selects a separate profile")

        expect(memory.match(bundleID: "test.editor", identity: "New document", singleWindow: true,
                            excluding: [], in: desk)?.id == editor.id, "single changing-title window restores")
        expect(memory.match(bundleID: "test.editor", identity: "New document", singleWindow: false,
                            excluding: [], in: desk) == nil, "multiple windows never use single-window fallback")
        expect(memory.match(bundleID: "test.editor", identity: editor.identity, singleWindow: true,
                            excluding: [editor.id], in: desk) == nil, "a saved position cannot be claimed twice")
        let other = record("desk", identity: "AXTitle:Other")
        memory.remember(other, in: desk)
        expect(match(memory, in: desk)?.id == editor.id, "distinct windows keep distinct placements")
        let ambiguous = record("desk")
        memory.remember(ambiguous, in: desk)
        expect(match(memory, in: desk) == nil, "ambiguous identities are not guessed")
        var moved = other
        moved.entry.widthFraction = 0.8
        memory.remember(moved, in: desk)
        expect(memory.profiles.first { $0.configuration == desk }?.records.count == 3,
               "moving a window updates its record without duplicating it")
        let before = memory.profiles.count
        memory.remember(record("absent"), in: desk)
        expect(memory.profiles.count == before, "an absent display cannot be learned into a profile")
        var invalid = other
        invalid.entry.widthFraction = .nan
        memory.remember(invalid, in: desk)
        expect(memory.profiles.first { $0.configuration == desk }?.records.last?.entry.widthFraction == 0.8,
               "invalid geometry cannot replace a valid placement")

        let decoded = try JSONDecoder().decode(WindowPlacementMemory.self, from: JSONEncoder().encode(memory))
        expect(decoded.match(bundleID: "test.editor", identity: other.identity, singleWindow: false,
                             excluding: [], in: desk)?.entry.widthFraction == 0.8, "profiles survive persistence")
        for index in 0...WindowPlacementMemory.recordLimit {
            memory.remember(record("desk", identity: "Window \(index)"), in: desk)
        }
        expect(memory.profiles.first { $0.configuration == desk }?.records.count == WindowPlacementMemory.recordLimit,
               "window history is bounded")
        for index in 0...WindowPlacementMemory.profileLimit {
            let config = configuration("display-\(index)")
            memory.remember(record("display-\(index)"), in: config)
        }
        expect(memory.profiles.count == WindowPlacementMemory.profileLimit, "display history is bounded")

        var session = WindowPlacementSession()
        let original = session.suspend()
        expect(session.settle(desk, generation: original), "current setup settles")
        expect(session.permits(desk, generation: original), "stable setup permits learning")
        let reconnect = session.suspend()
        expect(!session.permits(desk, generation: original), "disconnect cancels a queued desk save")
        expect(!session.settle(desk, generation: original), "stale reconnect cannot settle")
        expect(session.settle(laptop, generation: reconnect), "new setup settles")
        expect(!session.permits(desk, generation: reconnect), "old display setup cannot receive new geometry")
        session.suspend()
        expect(!session.permits(laptop, generation: reconnect), "sleep or disabling cancels pending learning")

        let suite = "test.window-placement.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = WindowPlacementStore(defaults: defaults)
        store.remember(editor, in: desk)
        let reopened = WindowPlacementStore(defaults: defaults)
        expect(match(reopened.memory, in: desk)?.id == editor.id, "store restores learned placement after relaunch")
        expect(failures == 0, "all window placement contracts pass")
        if failures > 0 { exit(1) }
        print("Window placement contracts passed")
    }

    static func match(_ memory: WindowPlacementMemory, in configuration: WindowPlacementConfiguration)
        -> WindowPlacementMemory.Record?
    {
        memory.match(bundleID: "test.editor", identity: "AXTitle:Editor", singleWindow: false,
                     excluding: [], in: configuration)
    }
}
