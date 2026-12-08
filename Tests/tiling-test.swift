import Carbon.HIToolbox
import CoreGraphics
import Foundation

@main
@MainActor
struct TilingTests {
    static var failures = 0
    static var assertions = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        assertions += 1
        if !condition() {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() throws {
        testWorkspaceIDsAndOrdering()
        testSpacingAndSingleWindowCaps()
        testLayoutTreeDwindleAndColumns()
        testLayoutTreeResizeBalanceAndDrops()
        testRulesEngineAndDefaults()
        testDirectionalNavigationAndRecentFocus()
        testWorkspaceEngineAndNativeTabs()
        testScratchpadAndFullscreenHold()
        testSmartSetupCategorization()
        try testParkingAndCorruptLedgerSalvage()
        testWindowMemoryCascadeAndGates()
        testJournalAndDiagnostics()
        testShortcutPresetAndProtection()
        testTilingStorePersistence()

        if failures > 0 {
            print("tiling-test failed: \(failures) failure(s) out of \(assertions) assertions")
            exit(1)
        }
        print("tiling-test passed (\(assertions) assertions)")
    }

    // MARK: - 1. Workspace IDs & Ordering

    static func testWorkspaceIDsAndOrdering() {
        expect(TilingWorkspaceID.numbered.count == 10, "10 numbered workspaces")
        expect(TilingWorkspaceID.named.count == 26, "26 named workspaces A-Z")
        expect(TilingWorkspaceID.number(1)?.defaultDisplaySelector == .main, "1 defaults to main")
        expect(TilingWorkspaceID.number(5)?.defaultDisplaySelector == .main, "5 defaults to main")
        expect(TilingWorkspaceID.number(6)?.defaultDisplaySelector == .secondary, "6 defaults to secondary")
        expect(TilingWorkspaceID.number(10)?.keyCapLabel == "0", "workspace 10 keycap is 0")
        expect(TilingWorkspaceID.letter("d")?.rawValue == "D", "letter uppercased")
        expect(TilingWorkspaceID.letter("D")?.defaultDisplaySelector == .main, "named defaults to main")
        expect(TilingWorkspaceID(rawValue: "11") == nil, "11 rejected")
        expect(TilingWorkspaceID(rawValue: "AB") == nil, "AB rejected")

        let custom = [
            TilingWorkspaceID.letter("Q")!,
            TilingWorkspaceID.letter("W")!,
            TilingWorkspaceID.number(2)!
        ]
        let sample = [
            TilingWorkspaceID.number(1)!,
            TilingWorkspaceID.number(2)!,
            TilingWorkspaceID.letter("W")!,
            TilingWorkspaceID.letter("Q")!,
            TilingWorkspaceID.letter("A")!
        ]
        let ordered = TilingWorkspaceID.ordered(sample, customOrder: custom)
        expect(
            ordered.map(\.rawValue) == ["Q", "W", "2", "1", "A"],
            "custom workspace order places listed first, then 1-10, then A-Z")
    }

    // MARK: - 2. Spacing & Single-Window Caps

    static func testSpacingAndSingleWindowCaps() {
        let spacing = TilingSpacing(
            inner: 6, outer: 10, top: 0, bottom: nil, left: nil, right: 20,
            singleWindowMaxWidth: 1440, singleWindowMaxHeight: 900)
        expect(spacing.resolvedTop == 0, "explicit 0 edge overrides outer")
        expect(spacing.resolvedBottom == 10, "unset edge follows outer")
        expect(spacing.resolvedLeft == 10, "unset left follows outer")
        expect(spacing.resolvedRight == 20, "explicit right overrides outer")

        let ultrawide = CGRect(x: 0, y: 0, width: 3440, height: 1440)
        let padded = spacing.paddedRect(in: ultrawide)
        expect(padded == CGRect(x: 10, y: 0, width: 3410, height: 1430), "padded rect applies per-edge gaps")

        let single = spacing.singleWindowFrame(in: ultrawide)
        expect(single.width == 1440 && single.height == 900, "single window centered at width and height caps")
        expect(abs(single.midX - padded.midX) <= 1, "single window horizontally centered")
        expect(abs(single.midY - padded.midY) <= 1, "single window vertically centered")

        // Outer padding gives way before tiled area drops below 320x240.
        let tiny = CGRect(x: 0, y: 0, width: 360, height: 260)
        let hugePad = TilingSpacing(
            inner: 0, outer: 120, top: nil, bottom: nil, left: nil, right: nil,
            singleWindowMaxWidth: 0, singleWindowMaxHeight: 0)
        let safePadded = hugePad.paddedRect(in: tiny)
        expect(safePadded.width >= 320 && safePadded.height >= 240, "outer padding preserves 320x240 minimum")
    }

    // MARK: - 3. Layout Tree (Dwindle & Columns)

    static func testLayoutTreeDwindleAndColumns() {
        let landscape = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let portrait = CGRect(x: 0, y: 0, width: 1000, height: 1600)
        let s1 = TilingSlotID(rawValue: 1)
        let s2 = TilingSlotID(rawValue: 2)
        let s3 = TilingSlotID(rawValue: 3)

        // Dwindle on landscape: 1 | (2 / 3)
        var dwindle = TilingLayoutTree()
        dwindle.insert(s1, mode: .dwindle, anchor: nil, displayBounds: landscape)
        dwindle.insert(s2, mode: .dwindle, anchor: s1, displayBounds: landscape)
        dwindle.insert(s3, mode: .dwindle, anchor: s2, displayBounds: landscape)
        let res = dwindle.layoutFrames(in: landscape, spacing: .zero)
        expect(res.frames[s1]?.width == 800 && res.frames[s1]?.height == 1000, "dwindle tile 1 takes left half")
        expect(res.frames[s2]?.width == 800 && res.frames[s2]?.height == 500, "dwindle tile 2 takes top-right")
        expect(res.frames[s3]?.width == 800 && res.frames[s3]?.height == 500, "dwindle tile 3 takes bottom-right")

        // Portrait splits vertically first.
        var portraitTree = TilingLayoutTree()
        portraitTree.insert(s1, mode: .dwindle, anchor: nil, displayBounds: portrait)
        portraitTree.insert(s2, mode: .dwindle, anchor: s1, displayBounds: portrait)
        let pRes = portraitTree.layoutFrames(in: portrait, spacing: .zero)
        expect(pRes.frames[s1]?.height == 800 && pRes.frames[s2]?.minY == 800, "portrait splits top/bottom first")

        // User-flipped root axis survives collapse to single tile and guides next insert.
        var axisTree = TilingLayoutTree()
        axisTree.insert(s1, mode: .dwindle, anchor: nil, displayBounds: landscape)
        axisTree.insert(s2, mode: .dwindle, anchor: s1, displayBounds: landscape)
        axisTree.toggleRootAxis()
        expect(axisTree.rootAxis == .vertical, "toggleRootAxis flips horizontal to vertical")
        _ = axisTree.remove(s2, mode: .dwindle, displayBounds: landscape)
        axisTree.insert(s3, mode: .dwindle, anchor: s1, displayBounds: landscape)
        expect(axisTree.rootAxis == .vertical, "preserved user axis guides next tile")

        // Columns adds equal side-by-side siblings.
        var cols = TilingLayoutTree()
        cols.insert(s1, mode: .columns, anchor: nil, displayBounds: landscape)
        cols.insert(s2, mode: .columns, anchor: s1, displayBounds: landscape)
        cols.insert(s3, mode: .columns, anchor: s2, displayBounds: landscape)
        let cRes = cols.layoutFrames(in: landscape, spacing: .zero)
        expect(abs((cRes.frames[s1]?.width ?? 0) - 533) <= 1, "columns splits 3 tiles equally")
        expect(cRes.frames[s3]?.maxX == 1600, "columns fills display exactly with zero seam")

        // Temporary stacking when app minimums exceed display width.
        let mins: [TilingSlotID: CGSize] = [
            s1: CGSize(width: 900, height: 400),
            s2: CGSize(width: 900, height: 400),
            s3: CGSize(width: 900, height: 400)
        ]
        let stacked = cols.layoutFrames(in: landscape, spacing: .zero, minimumSizes: mins)
        expect(stacked.stackedSlots.count == 3, "refusing minimums trigger temporary stacking")
        expect(stacked.frames[s1] == landscape && stacked.frames[s2] == landscape, "stacked tiles share full canvas")

        // Fullscreen Layout gives every tile full single-window frame while preserving tree.
        let fs = cols.layoutFrames(in: landscape, spacing: .zero, fullscreenLayout: true)
        expect(fs.frames[s1] == landscape && fs.frames[s3] == landscape, "fullscreen layout expands all tiles")
        expect(cols.slots == [s1, s2, s3], "fullscreen layout leaves tree intact")
    }

    // MARK: - 4. Resize, Balance & Drag Drop

    static func testLayoutTreeResizeBalanceAndDrops() {
        let bounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let s1 = TilingSlotID(rawValue: 1)
        let s2 = TilingSlotID(rawValue: 2)
        var tree = TilingLayoutTree()
        tree.insert(s1, mode: .columns, anchor: nil, displayBounds: bounds)
        tree.insert(s2, mode: .columns, anchor: s1, displayBounds: bounds)

        expect(tree.resize(slot: s1, delta: 100, in: bounds, spacing: .zero), "grow tile succeeds")
        let grown = tree.layoutFrames(in: bounds, spacing: .zero).frames
        expect(grown[s1]?.width == 700 && grown[s2]?.width == 500, "tile grew by 100pt and sibling yielded")

        expect(tree.resize(slot: s1, axis: .horizontal, targetPoints: 900, in: bounds, spacing: .zero), "exact width resize")
        let exact = tree.layoutFrames(in: bounds, spacing: .zero).frames
        expect(exact[s1]?.width == 900 && exact[s2]?.width == 300, "exact width lands at 900pt")

        expect(tree.balance(around: s1), "balance succeeds")
        let balanced = tree.layoutFrames(in: bounds, spacing: .zero).frames
        expect(balanced[s1]?.width == 600 && balanced[s2]?.width == 600, "balance restores 50/50 split")

        // Drag drop classification: swap center, nest edge, edge dock, portrait rows.
        let centerDrop = tree.classifyDrop(
            dragged: s1, pointer: CGPoint(x: 900, y: 400), displayBounds: bounds,
            spacing: .zero, portraitEdgeRows: false, armedEdgeBands: true)
        expect(centerDrop == .swap(s2), "center drop swaps sibling")

        let edgeDock = tree.classifyDrop(
            dragged: s1, pointer: CGPoint(x: 1190, y: 400), displayBounds: bounds,
            spacing: .zero, portraitEdgeRows: false, armedEdgeBands: true)
        expect(edgeDock == .edgeDock(.right), "right screen edge docks full column")

        let portrait = CGRect(x: 0, y: 0, width: 800, height: 1400)
        let topDock = tree.classifyDrop(
            dragged: s1, pointer: CGPoint(x: 400, y: 20), displayBounds: portrait,
            spacing: .zero, portraitEdgeRows: true, armedEdgeBands: true)
        expect(topDock == .edgeDock(.up), "portrait top edge band docks half-height row")
    }

    // MARK: - 5. Rules Engine & Defaults

    static func testRulesEngineAndDefaults() {
        expect(TilingDefaultFloatingBundles.floatsByDefault("com.apple.calculator"), "Calculator floats by default")
        expect(TilingDefaultFloatingBundles.floatsByDefault("COM.APPLE.STICKIES"), "bundle matching is case-insensitive")
        expect(!TilingDefaultFloatingBundles.floatsByDefault("com.apple.Safari"), "Safari tiles by default")

        let rules = [
            TilingRule(bundleID: "com.apple.Stickies", action: .tile),
            TilingRule(bundleID: "com.apple.Safari", titleContains: "Work —", action: .route(workspace: .number(3)!, scope: .first)),
            TilingRule(bundleID: "com.granola.app", action: .ignore),
            TilingRule(bundleID: "pl.maketheweb.cleanshotx", action: .pin)
        ]

        let stickies = TilingRuleEngine.evaluate(
            bundleID: "com.apple.Stickies", title: "Note", isResizable: true, isDialog: false, rules: rules)
        expect(stickies.management == .tile, "explicit tile rule overrides built-in floating utility")

        let safariWork = TilingRuleEngine.evaluate(
            bundleID: "com.apple.Safari", title: "work — PR #42", isResizable: true, isDialog: false, rules: rules)
        expect(safariWork.routedWorkspace == .number(3) && safariWork.routeScope == .all, "titleContains routes case-insensitively")

        let ignored = TilingRuleEngine.evaluate(
            bundleID: "com.granola.app", title: "Meeting", isResizable: true, isDialog: false, rules: rules)
        expect(ignored.management == .ignore, "ignore rule leaves window unmanaged")

        let pinned = TilingRuleEngine.evaluate(
            bundleID: "pl.maketheweb.cleanshotx", title: "Capture", isResizable: false, isDialog: false, rules: rules)
        expect(pinned.management == .pin, "pin rule pins window")
    }

    // MARK: - 6. Directional Navigation & Recent Focus

    static func testDirectionalNavigationAndRecentFocus() {
        let s1 = TilingSlotID(rawValue: 1)
        let s2 = TilingSlotID(rawValue: 2)
        let s3 = TilingSlotID(rawValue: 3)
        let ws = TilingWorkspaceID.number(1)!
        let c1 = TilingNavigation.TileCandidate(workspace: ws, slot: s1, frame: CGRect(x: 0, y: 0, width: 600, height: 800), displayUUID: "d1")
        let c2 = TilingNavigation.TileCandidate(workspace: ws, slot: s2, frame: CGRect(x: 600, y: 0, width: 600, height: 400), displayUUID: "d1")
        let c3 = TilingNavigation.TileCandidate(workspace: ws, slot: s3, frame: CGRect(x: 600, y: 400, width: 600, height: 400), displayUUID: "d1")

        // Without recent focus, from 1 going right picks nearest center; with recent focus [s3, s1, s2] picks s3.
        let recent = TilingNavigation.directionalTarget(
            from: c1, direction: .right, candidates: [c1, c2, c3],
            recentOrder: [s3, s1, s2], prefersRecentFocus: true)
        expect(recent?.slot == s3, "recent focus returns to most recently focused bordering tile")

        // Fullscreen stack stepping.
        expect(TilingNavigation.fullscreenStackStep(from: s1, direction: .right, tileOrder: [s1, s2, s3]) == s2, "fullscreen right steps next")
        expect(TilingNavigation.fullscreenStackStep(from: s1, direction: .left, tileOrder: [s1, s2, s3]) == nil, "fullscreen left stops at start")

        // Workspace cycle wraps.
        expect(TilingNavigation.cycleWindow(current: 3, ordered: [1, 2, 3], backwards: false) == 1, "cycle wraps forward")
        expect(TilingNavigation.cycleWindow(current: 1, ordered: [1, 2, 3], backwards: true) == 3, "cycle wraps backward")
    }

    // MARK: - 7. Workspace Engine & Native Tabs

    static func testWorkspaceEngineAndNativeTabs() {
        let main = TilingDisplay(uuid: "main", name: "Studio Display", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), visibleFrame: CGRect(x: 0, y: 25, width: 1920, height: 1055), isMain: true, isBuiltin: false)
        let right = TilingDisplay(uuid: "right", name: "Studio Display", frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080), visibleFrame: CGRect(x: 1920, y: 25, width: 1920, height: 1055), isMain: false, isBuiltin: false)
        let laptop = TilingDisplay(uuid: "builtin", name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: CGRect(x: 0, y: 37, width: 1512, height: 945), isMain: true, isBuiltin: true)

        expect(TilingDisplay.isBuiltinOnlyTopology([laptop]), "laptop alone is built-in only")
        expect(!TilingDisplay.isBuiltinOnlyTopology([laptop, main]), "laptop with external is not built-in only")
        expect(!TilingDisplay.isBuiltinOnlyTopology([main]), "desktop Mac is never built-in only")

        let labels = TilingDisplay.labels(for: [right, main], physicalDisambiguation: true)
        expect(labels["main"]?.contains("left") == true && labels["right"]?.contains("right") == true, "same-named displays get left/right labels")

        var engine = TilingEngineState()
        let w1 = TilingLiveWindow(
            windowID: 100, pid: 50, bundleID: "com.mitchellh.ghostty", appName: "Ghostty",
            title: "Tab 1", documentPath: nil, frame: CGRect(x: 0, y: 25, width: 960, height: 1055),
            isResizable: true, isDialog: false, isMinimized: false, isHiddenApp: false,
            isNativeFullScreen: false, isFocused: true)
        engine.reconcile(
            liveWindows: [w1], displays: [main, right], layoutMode: .dwindle,
            spacing: .zero, assignments: [], rules: [], extraNamed: [], customOrder: [])
        guard case .tiled(_, let originalSlot)? = engine.windows[100]?.residency else {
            expect(false, "initial Ghostty window should tile")
            return
        }

        // Native tab replacement: physical window 100 disappears and 101 appears at same frame.
        var w2 = w1
        w2.windowID = 101
        w2.title = "Tab 2"
        engine.reconcile(
            liveWindows: [w2], displays: [main, right], layoutMode: .dwindle,
            spacing: .zero, assignments: [], rules: [], extraNamed: [], customOrder: [])
        expect(engine.windows[100] == nil && engine.windows[101] != nil, "physical window replaced")
        if case .tiled(_, let newSlot)? = engine.windows[101]?.residency {
            expect(newSlot == originalSlot, "native tab keeps exact logical slot ID")
        } else {
            expect(false, "replaced tab must stay tiled")
        }

        // Back-and-forth history across workspace switches.
        _ = engine.switchToWorkspace(.number(2)!, displays: [main, right], assignments: [], focusedWindowID: 101, allowRepeatCycle: false, emptyWorkspaceFocusEnabled: false)
        expect(engine.backAndForthTarget(currentWorkspace: .number(2)!) == .number(1)!, "back-and-forth returns to workspace 1")
    }

    // MARK: - 8. Scratchpad & Fullscreen Hold

    static func testScratchpadAndFullscreenHold() {
        let display = TilingDisplay(uuid: "m", name: "Main", frame: CGRect(x: 0, y: 0, width: 1600, height: 1000), visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000), isMain: true, isBuiltin: false)
        var engine = TilingEngineState()
        let w1 = TilingLiveWindow(
            windowID: 201, pid: 10, bundleID: "com.apple.Terminal", appName: "Terminal",
            title: "zsh", documentPath: nil, frame: CGRect(x: 0, y: 0, width: 800, height: 600),
            isResizable: true, isDialog: false, isMinimized: false, isHiddenApp: false,
            isNativeFullScreen: false, isFocused: true)
        engine.reconcile(
            liveWindows: [w1], displays: [display], layoutMode: .dwindle,
            spacing: .zero, assignments: [], rules: [], extraNamed: [], customOrder: [])

        // Toggle Fullscreen Layout, then minimize -> heldFullscreenLayout preserves mode.
        expect(engine.toggleFullscreenLayout(on: .number(1)!), "fullscreen layout enabled")
        var minimized = w1
        minimized.isMinimized = true
        engine.reconcile(
            liveWindows: [minimized], displays: [display], layoutMode: .dwindle,
            spacing: .zero, assignments: [], rules: [], extraNamed: [], customOrder: [])
        expect(engine.workspaces[.number(1)!]?.heldFullscreenLayout == true, "minimizing last tile holds fullscreen layout")
        engine.reconcile(
            liveWindows: [w1], displays: [display], layoutMode: .dwindle,
            spacing: .zero, assignments: [], rules: [], extraNamed: [], customOrder: [])
        expect(engine.workspaces[.number(1)!]?.fullscreenLayout == true, "returning tile resumes fullscreen layout")

        // Scratchpad mark, summon, hide, unmark.
        let marked = engine.markOrUnmarkScratchpad(
            windowID: 201, currentWorkspace: .number(1)!, layoutMode: .dwindle,
            displays: [display], assignments: [], spacing: .zero)
        if case .parked(201, _) = marked { expect(true, "window parked in scratchpad") } else { expect(false, "expected parked") }

        let summoned = engine.toggleScratchpad(on: .number(2)!, displayBounds: display.visibleFrame)
        if case .summoned(201, let frame) = summoned {
            expect(frame.width == 1200 && frame.height == 750, "scratchpad summons at 75% centered")
        } else {
            expect(false, "expected summoned")
        }

        let hidden = engine.toggleScratchpad(on: .number(2)!, displayBounds: display.visibleFrame)
        if case .hidden(201, _) = hidden { expect(true, "second toggle hides scratchpad window") } else { expect(false, "expected hidden") }
    }

    // MARK: - 9. Smart Setup Categorization

    static func testSmartSetupCategorization() {
        let sample: [TilingLiveWindow] = [
            TilingLiveWindow(windowID: 1, pid: 1, bundleID: "com.apple.Safari", appName: "Safari", title: "", documentPath: nil, frame: .zero, isResizable: true, isDialog: false, isMinimized: false, isHiddenApp: false, isNativeFullScreen: false, isFocused: false),
            TilingLiveWindow(windowID: 2, pid: 2, bundleID: "com.mitchellh.ghostty", appName: "Ghostty", title: "", documentPath: nil, frame: .zero, isResizable: true, isDialog: false, isMinimized: false, isHiddenApp: false, isNativeFullScreen: false, isFocused: false),
            TilingLiveWindow(windowID: 3, pid: 3, bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", title: "", documentPath: nil, frame: .zero, isResizable: true, isDialog: false, isMinimized: false, isHiddenApp: false, isNativeFullScreen: false, isFocused: false),
            TilingLiveWindow(windowID: 4, pid: 4, bundleID: "com.apple.calculator", appName: "Calculator", title: "", documentPath: nil, frame: .zero, isResizable: false, isDialog: false, isMinimized: false, isHiddenApp: false, isNativeFullScreen: false, isFocused: false)
        ]
        let plan = TilingEngineState.suggestedArrangement(for: sample)
        expect(plan.first { $0.windowID == 1 }?.workspace == .number(1), "Safari suggested on workspace 1")
        expect(plan.first { $0.windowID == 2 }?.workspace == .number(2), "Ghostty suggested on workspace 2")
        expect(plan.first { $0.windowID == 3 }?.workspace == .number(3), "Slack suggested on workspace 3")
        expect(plan.first { $0.windowID == 4 }?.floats == true, "Calculator suggested floating")
    }

    // MARK: - 10. Parking & Corrupt Ledger Salvage

    static func testParkingAndCorruptLedgerSalvage() throws {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let middle = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let right = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        let origin = TilingParking.parkingOrigin(
            for: CGSize(width: 800, height: 600), on: right, avoiding: [left, middle, right])
        expect(origin.x == right.maxX - 1, "parks off outer right edge with zero spill onto middle display")

        let disconnected = TilingParking.recoveryFrame(
            for: CGRect(x: 2000, y: 100, width: 1000, height: 700), on: [middle])
        expect(middle.contains(disconnected), "disconnected display recovery clamps onto connected display")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tiling-ledger-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("tiling-parked-windows.json")

        let ledger = TilingParkingLedger(fileURL: url)
        let record = TilingParkedRecord(
            windowID: 42, pid: 99, bundleID: "com.apple.Safari", workspace: .number(2)!,
            recoveryFrame: CGRect(x: 10, y: 20, width: 800, height: 600),
            wasFloating: false, wasScratchpad: false, parkedAt: Date())
        expect(ledger.record(record), "ledger records synchronously")
        let perms = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0
        expect(perms == 0o600, "parking ledger is mode 0600")

        // Corrupt JSON array salvage keeps valid entry and quarantines malformed element.
        let validData = try JSONEncoder().encode(record)
        let validObj = try JSONSerialization.jsonObject(with: validData)
        let mixed: [Any] = [validObj, ["broken": true]]
        try JSONSerialization.data(withJSONObject: mixed).write(to: url)
        let salvaged = TilingParkingLedger(fileURL: url)
        expect(salvaged.entries[42] == record, "corrupt array salvages valid entry")
        expect(salvaged.salvagedCorruptCount == 1, "corrupt element counted and quarantined")
    }

    // MARK: - 11. Window Memory Cascade & Gates

    static func testWindowMemoryCascadeAndGates() {
        var memory = TilingWindowMemory()
        let start = Date(timeIntervalSince1970: 10_000)
        memory.remember(
            bundleID: "com.apple.Safari",
            placements: [
                .init(workspace: .number(1)!, isFloating: false, lastFrame: CGRect(x: 0, y: 0, width: 900, height: 800), documentPath: "/doc/a", title: "Alpha"),
                .init(workspace: .number(3)!, isFloating: true, lastFrame: CGRect(x: 200, y: 200, width: 600, height: 500), documentPath: nil, title: "Work — Spec")
            ],
            now: start)

        expect(
            memory.shouldRecall(
                bundleID: "com.apple.Safari", startedAt: start, now: start.addingTimeInterval(20),
                seenInSession: false, lastQuitAt: nil, previousProcessAlive: false, incomingWindowCount: 1),
            "startup recall active within 60s")
        expect(
            !memory.shouldRecall(
                bundleID: "com.apple.Safari", startedAt: start, now: start.addingTimeInterval(120),
                seenInSession: true, lastQuitAt: nil, previousProcessAlive: false, incomingWindowCount: 1),
            "ordinary later single-window launch does not recall")
        expect(
            memory.shouldRecall(
                bundleID: "com.apple.Safari", startedAt: start, now: start.addingTimeInterval(300),
                seenInSession: true, lastQuitAt: nil, previousProcessAlive: false, incomingWindowCount: 2),
            "multi-workspace restored arrangement recalls")

        let matched = memory.match(
            bundleID: "com.apple.Safari",
            candidates: [
                .init(documentPath: nil, title: "Work — Spec", frame: .zero),
                .init(documentPath: "/doc/a", title: "Renamed", frame: .zero)
            ],
            enabledWorkspaces: Set(TilingWorkspaceID.numbered))
        expect(matched[0]?.workspace == .number(3) && matched[0]?.isFloating == true, "exact title matched floating workspace 3")
        expect(matched[1]?.workspace == .number(1), "AXDocument path matched workspace 1 even after rename")
    }

    // MARK: - 12. Journal & Diagnostics

    static func testJournalAndDiagnostics() {
        let now = Date(timeIntervalSince1970: 50_000)
        let journal = TilingJournal()
        journal.record(kind: .started, summary: "ok", now: now.addingTimeInterval(-3600))
        journal.record(kind: .recalledPlacement, summary: "safari", now: now.addingTimeInterval(-100))
        journal.record(kind: .rollback, summary: "slow app", now: now.addingTimeInterval(-50))
        let counts = journal.summaryCounts(since: now.addingTimeInterval(-86_400))
        expect(counts.starts == 1 && counts.recalls == 1 && counts.anomalies == 1, "24h doctor counts accurate")
    }

    // MARK: - 13. Shortcut Preset & Non-US Protection

    static func testShortcutPresetAndProtection() {
        let external: Set<TilingShortcutPreset.Chord> = [
            TilingShortcutPreset.Chord(keyCode: kVK_ANSI_1, modifiers: optionKey)
        ]
        // Simulate German QWERTZ where Option+L types "@".
        let plan = TilingShortcutPreset.plan(
            base: .option,
            scratchpadEnabled: true,
            enabledNamedWorkspaces: [.letter("D")!],
            externalOccupied: external,
            characterForPlainOption: { keyCode in keyCode == kVK_ANSI_L ? "@" : nil })

        expect(plan.skippedProtected.contains { $0.chord.keyCode == kVK_ANSI_L }, "German Option+L (@) protected on plain Option")
        expect(plan.skippedConflicts.contains { $0.chord.keyCode == kVK_ANSI_1 }, "external conflict skipped")
        expect(plan.toApply.contains { $0.target == .switchWorkspace(.letter("D")!) }, "enabled named workspace D included")
        expect(plan.toApply.contains { $0.target == .command("command:tiling-toggle-scratchpad") }, "scratchpad shortcuts included when enabled")
    }

    // MARK: - 14. TilingStore Persistence

    static func testTilingStorePersistence() {
        let suiteName = "com.tinycast.tiling-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TilingStore(defaults: defaults)
        store.addRule(TilingRule(bundleID: "com.apple.Safari", action: .route(workspace: .letter("D")!, scope: .all)))
        store.setAssignment(.uuid("disp-2"), for: .number(3)!)
        store.setWorkspaceOrder([.number(1)!, .letter("D")!])

        let reloaded = TilingStore(defaults: defaults)
        expect(reloaded.rules.count == 1, "rules persisted")
        expect(reloaded.namedWorkspaces.contains(.letter("D")!), "routing to named workspace enables it")
        expect(reloaded.selector(for: .number(3)!) == .uuid("disp-2"), "workspace display assignment persisted")
        expect(reloaded.workspaceOrder == [.number(1)!, .letter("D")!], "workspace order persisted")
    }
}
