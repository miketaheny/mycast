// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import CoreGraphics
import Foundation

/// Stable logical slot identifier that survives native-tab physical window replacement.
struct TilingSlotID: Hashable, Codable, Sendable, Comparable {
    let rawValue: UInt64

    static func < (lhs: TilingSlotID, rhs: TilingSlotID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

enum TilingSplitAxis: String, Codable, Sendable {
    case horizontal
    case vertical

    var toggled: TilingSplitAxis {
        self == .horizontal ? .vertical : .horizontal
    }

    static func longerSide(of size: CGSize) -> TilingSplitAxis {
        size.width >= size.height ? .horizontal : .vertical
    }
}

/// Distinguishes engine-chosen Dwindle splits from user-arranged splits that must keep their axis.
enum TilingSplitOrigin: String, Codable, Sendable {
    case automatic
    case user
}

enum TilingDirection: String, CaseIterable, Codable, Sendable {
    case left
    case down
    case up
    case right

    var axis: TilingSplitAxis {
        switch self {
        case .left, .right: .horizontal
        case .up, .down: .vertical
        }
    }

    var isPositive: Bool {
        self == .right || self == .down
    }
}

/// Drop zone classified from pointer location during a tile drag.
enum TilingDropZone: Equatable, Sendable {
    case edgeDock(TilingDirection)
    case swap(TilingSlotID)
    case nest(target: TilingSlotID, side: TilingDirection)
}

/// Pure nested split tree governing tile geometry, weights, reordering, resizing, and drag drops.
struct TilingLayoutTree: Equatable, Codable, Sendable {
    static let minimumTileLength: CGFloat = 50
    static let keyboardResizeStep: CGFloat = 50
    static let edgeDockBandFraction: CGFloat = 0.08
    static let edgeDockBandMin: CGFloat = 44
    static let edgeDockBandMax: CGFloat = 96
    static let nestEdgeFraction: CGFloat = 0.28

    struct Branch: Equatable, Codable, Sendable {
        var weight: CGFloat
        var node: Node
    }

    indirect enum Node: Equatable, Codable, Sendable {
        case leaf(TilingSlotID)
        case split(axis: TilingSplitAxis, origin: TilingSplitOrigin, children: [Branch])
    }

    var root: Node?
    /// Remembered axis when a user-arranged root split collapsed down to one surviving tile.
    var preservedSingleAxis: TilingSplitAxis?

    init(root: Node? = nil, preservedSingleAxis: TilingSplitAxis? = nil) {
        self.root = root
        self.preservedSingleAxis = preservedSingleAxis
    }

    var isEmpty: Bool { root == nil }

    var slots: [TilingSlotID] {
        guard let root else { return [] }
        var result: [TilingSlotID] = []
        collectSlots(root, into: &result)
        return result
    }

    var rootAxis: TilingSplitAxis {
        if case .split(let axis, _, _) = root { return axis }
        return preservedSingleAxis ?? .horizontal
    }

    func contains(_ slot: TilingSlotID) -> Bool {
        slots.contains(slot)
    }

    // MARK: - Insertion & Removal

    mutating func insert(
        _ slot: TilingSlotID, mode: TilingLayoutMode, anchor: TilingSlotID?,
        displayBounds: CGRect, spacing: TilingSpacing = .zero
    ) {
        guard !contains(slot) else { return }
        guard let currentRoot = root else {
            root = .leaf(slot)
            return
        }
        let target = anchor.flatMap { contains($0) ? $0 : nil } ?? slots.last
        switch mode {
        case .dwindle:
            let frames = layoutFrames(in: displayBounds, spacing: spacing).frames
            if case .leaf(let sole) = currentRoot {
                let axis = preservedSingleAxis ?? TilingSplitAxis.longerSide(of: displayBounds.size)
                let origin: TilingSplitOrigin = preservedSingleAxis != nil ? .user : .automatic
                preservedSingleAxis = nil
                root = .split(
                    axis: axis, origin: origin,
                    children: [Branch(weight: 1, node: .leaf(sole)), Branch(weight: 1, node: .leaf(slot))])
                return
            }
            guard let target else { return }
            let targetFrame = frames[target] ?? displayBounds
            let axis = TilingSplitAxis.longerSide(of: targetFrame.size)
            root = splitLeaf(currentRoot, target: target, newSlot: slot, axis: axis, origin: .automatic)
        case .columns:
            if case .leaf(let sole) = currentRoot {
                let axis = preservedSingleAxis ?? .horizontal
                let origin: TilingSplitOrigin = preservedSingleAxis != nil ? .user : .automatic
                preservedSingleAxis = nil
                root = .split(
                    axis: axis, origin: origin,
                    children: [Branch(weight: 1, node: .leaf(sole)), Branch(weight: 1, node: .leaf(slot))])
                return
            }
            if let target, let updated = appendSibling(in: currentRoot, nextTo: target, newSlot: slot) {
                root = updated
            } else if case .split(let axis, let origin, var children) = currentRoot {
                let average = averageWeight(children)
                children.append(Branch(weight: average, node: .leaf(slot)))
                root = .split(axis: axis, origin: origin, children: children)
            }
        }
    }

    @discardableResult
    mutating func remove(
        _ slot: TilingSlotID, mode: TilingLayoutMode = .dwindle,
        displayBounds: CGRect = CGRect(x: 0, y: 0, width: 1440, height: 900),
        spacing: TilingSpacing = .zero
    ) -> Bool {
        guard let currentRoot = root, contains(slot) else { return false }
        let hadUserRootAxis: TilingSplitAxis?
        if case .split(let axis, .user, _) = currentRoot {
            hadUserRootAxis = axis
        } else {
            hadUserRootAxis = nil
        }
        let next = removeSlot(from: currentRoot, target: slot)
        root = next
        if case .leaf = next {
            preservedSingleAxis = hadUserRootAxis
        } else if next == nil {
            preservedSingleAxis = nil
        }
        if mode == .dwindle, let updatedRoot = root {
            let canvas = spacing.paddedRect(in: displayBounds)
            root = reorientAutomaticSplits(updatedRoot, in: canvas, gap: CGFloat(spacing.resolvedInner))
        }
        return true
    }

    // MARK: - Axis, Balance, Resize, Reorder

    mutating func toggleRootAxis() {
        switch root {
        case .split(let axis, _, let children):
            root = .split(axis: axis.toggled, origin: .user, children: children)
        case .leaf:
            preservedSingleAxis = (preservedSingleAxis ?? .horizontal).toggled
        case nil:
            break
        }
    }

    @discardableResult
    mutating func balance(around slot: TilingSlotID) -> Bool {
        guard let currentRoot = root, let updated = balanceParent(of: slot, in: currentRoot) else {
            return false
        }
        root = updated
        return true
    }

    @discardableResult
    mutating func resize(
        slot: TilingSlotID, delta: CGFloat, in displayBounds: CGRect, spacing: TilingSpacing,
        minimumSizes: [TilingSlotID: CGSize] = [:]
    ) -> Bool {
        guard let currentRoot = root else { return false }
        let canvas = spacing.paddedRect(in: displayBounds)
        let gap = CGFloat(spacing.resolvedInner)
        guard let updated = resizeImmediateParent(
            of: slot, delta: delta, in: currentRoot, rect: canvas, gap: gap,
            minimumSizes: minimumSizes)
        else { return false }
        root = updated
        return true
    }

    @discardableResult
    mutating func resize(
        slot: TilingSlotID, axis: TilingSplitAxis, targetPoints: CGFloat,
        in displayBounds: CGRect, spacing: TilingSpacing,
        minimumSizes: [TilingSlotID: CGSize] = [:]
    ) -> Bool {
        guard let currentRoot = root, targetPoints.isFinite else { return false }
        let canvas = spacing.paddedRect(in: displayBounds)
        let gap = CGFloat(spacing.resolvedInner)
        guard let updated = resizeNearestAxisSplit(
            of: slot, axis: axis, targetPoints: max(Self.minimumTileLength, targetPoints),
            in: currentRoot, rect: canvas, gap: gap, minimumSizes: minimumSizes)
        else { return false }
        root = updated
        return true
    }

    /// Moves a tile in `direction`, returning false if already at the outer edge (for cross-display).
    mutating func move(_ slot: TilingSlotID, direction: TilingDirection) -> Bool {
        guard let currentRoot = root, contains(slot) else { return false }
        if let swapped = moveWithinMatchingSplit(slot, direction: direction, in: currentRoot) {
            root = swapped
            return true
        }
        // Perpendicular move on a single-axis root re-orients or nests into a mixed split.
        if case .split(let axis, _, let children) = currentRoot, axis != direction.axis,
            children.count >= 2
        {
            if children.count == 2 {
                let first = children[0]
                let second = children[1]
                let ordered: [Branch]
                if containsSlot(slot, in: first.node) {
                    ordered = direction.isPositive ? [second, first] : [first, second]
                } else {
                    ordered = direction.isPositive ? [first, second] : [second, first]
                }
                root = .split(axis: direction.axis, origin: .user, children: ordered)
                return true
            }
            if let pulled = removeSlot(from: currentRoot, target: slot) {
                let moved = Branch(weight: 1, node: .leaf(slot))
                let rest = Branch(weight: 1, node: pulled)
                let branches = direction.isPositive ? [rest, moved] : [moved, rest]
                root = .split(axis: direction.axis, origin: .user, children: branches)
                return true
            }
        }
        return false
    }

    @discardableResult
    mutating func swap(_ first: TilingSlotID, _ second: TilingSlotID) -> Bool {
        guard first != second, let currentRoot = root, contains(first), contains(second) else {
            return false
        }
        root = swapLeaves(currentRoot, first: first, second: second)
        return true
    }

    @discardableResult
    mutating func applyDrop(
        _ dragged: TilingSlotID, zone: TilingDropZone, displayBounds: CGRect,
        spacing: TilingSpacing
    ) -> Bool {
        switch zone {
        case .swap(let target):
            return swap(dragged, target)
        case .nest(let target, let side):
            guard dragged != target, contains(target) else { return false }
            _ = remove(dragged, mode: .columns, displayBounds: displayBounds, spacing: spacing)
            guard let remaining = root else {
                root = .leaf(dragged)
                return true
            }
            root = nestLeaf(remaining, target: target, inserted: dragged, side: side)
            return true
        case .edgeDock(let side):
            guard slots.count >= 2 else { return false }
            _ = remove(dragged, mode: .columns, displayBounds: displayBounds, spacing: spacing)
            guard let remaining = root else {
                root = .leaf(dragged)
                return true
            }
            let docked = Branch(weight: 1, node: .leaf(dragged))
            let others = Branch(weight: 1, node: remaining)
            let branches = side.isPositive ? [others, docked] : [docked, others]
            root = .split(axis: side.axis, origin: .user, children: branches)
            return true
        }
    }

    /// Classifies a pointer drop over `displayBounds` (left/right bands + optional portrait rows).
    func classifyDrop(
        dragged: TilingSlotID, pointer: CGPoint, displayBounds: CGRect, spacing: TilingSpacing,
        portraitEdgeRows: Bool, armedEdgeBands: Bool
    ) -> TilingDropZone? {
        guard slots.count >= 2 else { return nil }
        let band = min(
            Self.edgeDockBandMax,
            max(Self.edgeDockBandMin, min(displayBounds.width, displayBounds.height) * Self.edgeDockBandFraction))
        let inLeft = pointer.x <= displayBounds.minX + band
        let inRight = pointer.x >= displayBounds.maxX - band
        if armedEdgeBands {
            if inLeft { return .edgeDock(.left) }
            if inRight { return .edgeDock(.right) }
            if portraitEdgeRows, displayBounds.height > displayBounds.width {
                if pointer.y <= displayBounds.minY + band { return .edgeDock(.up) }
                if pointer.y >= displayBounds.maxY - band { return .edgeDock(.down) }
            }
        }
        let frames = layoutFrames(in: displayBounds, spacing: spacing).frames
        guard let (target, rect) = frames.first(where: { $0.key != dragged && $0.value.contains(pointer) })
        else { return nil }

        let insetX = rect.width * Self.nestEdgeFraction
        let insetY = rect.height * Self.nestEdgeFraction
        let distLeft = pointer.x - rect.minX
        let distRight = rect.maxX - pointer.x
        let distTop = pointer.y - rect.minY
        let distBottom = rect.maxY - pointer.y
        let minDist = min(min(distLeft, distRight), min(distTop, distBottom))
        if minDist == distLeft, distLeft < insetX { return .nest(target: target, side: .left) }
        if minDist == distRight, distRight < insetX { return .nest(target: target, side: .right) }
        if minDist == distTop, distTop < insetY { return .nest(target: target, side: .up) }
        if minDist == distBottom, distBottom < insetY { return .nest(target: target, side: .down) }
        return .swap(target)
    }

    // MARK: - Frame Layout

    struct LayoutResult: Equatable, Sendable {
        var frames: [TilingSlotID: CGRect]
        var stackedSlots: Set<TilingSlotID>
    }

    func layoutFrames(
        in displayBounds: CGRect, spacing: TilingSpacing,
        minimumSizes: [TilingSlotID: CGSize] = [:],
        fullscreenLayout: Bool = false
    ) -> LayoutResult {
        guard let root else { return LayoutResult(frames: [:], stackedSlots: []) }
        if fullscreenLayout {
            let full = spacing.singleWindowFrame(in: displayBounds)
            var result: [TilingSlotID: CGRect] = [:]
            for slot in slots { result[slot] = full }
            return LayoutResult(frames: result, stackedSlots: [])
        }
        if case .leaf(let sole) = root {
            return LayoutResult(
                frames: [sole: spacing.singleWindowFrame(in: displayBounds)], stackedSlots: [])
        }
        let canvas = spacing.paddedRect(in: displayBounds)
        let gap = CGFloat(spacing.resolvedInner)
        var frames: [TilingSlotID: CGRect] = [:]
        var stacked = Set<TilingSlotID>()
        computeFrames(
            root, in: canvas, gap: gap, minimumSizes: minimumSizes,
            frames: &frames, stacked: &stacked)
        return LayoutResult(frames: frames, stackedSlots: stacked)
    }

    // MARK: - Tree Internals

    private func computeFrames(
        _ node: Node, in rect: CGRect, gap: CGFloat, minimumSizes: [TilingSlotID: CGSize],
        frames: inout [TilingSlotID: CGRect], stacked: inout Set<TilingSlotID>
    ) {
        switch node {
        case .leaf(let slot):
            frames[slot] = snapRect(rect)
        case .split(let axis, _, let children):
            guard !children.isEmpty else { return }
            let count = children.count
            let totalAxis = axis == .horizontal ? rect.width : rect.height
            let totalGap = gap * CGFloat(max(0, count - 1))
            let usable = max(1, totalAxis - totalGap)
            let required = children.map { minimumLength(of: $0.node, axis: axis, gap: gap, minimumSizes: minimumSizes) }
            let sumRequired = required.reduce(0, +)

            // When apps refuse to fit side-by-side, stack them temporarily rather than clipping off-screen.
            if sumRequired > usable + 1, count > 1 {
                for branch in children {
                    var subSlots: [TilingSlotID] = []
                    collectSlots(branch.node, into: &subSlots)
                    stacked.formUnion(subSlots)
                    computeFrames(
                        branch.node, in: rect, gap: gap, minimumSizes: minimumSizes,
                        frames: &frames, stacked: &stacked)
                }
                return
            }

            let lengths = distribute(
                usable: usable, weights: children.map(\.weight), minimums: required)
            var cursor = axis == .horizontal ? rect.minX : rect.minY
            for (index, branch) in children.enumerated() {
                let length = lengths[index]
                let childRect: CGRect
                if axis == .horizontal {
                    childRect = CGRect(x: cursor, y: rect.minY, width: length, height: rect.height)
                } else {
                    childRect = CGRect(x: rect.minX, y: cursor, width: rect.width, height: length)
                }
                computeFrames(
                    branch.node, in: childRect, gap: gap, minimumSizes: minimumSizes,
                    frames: &frames, stacked: &stacked)
                cursor += length + gap
            }
        }
    }

    private func distribute(
        usable: CGFloat, weights: [CGFloat], minimums: [CGFloat]
    ) -> [CGFloat] {
        let count = weights.count
        guard count > 0 else { return [] }
        let safeWeights = weights.map { $0.isFinite && $0 > 0 ? $0 : 1 }
        var fixed = Array(repeating: false, count: count)
        var result = Array(repeating: CGFloat(0), count: count)
        var remainingSpace = usable

        while true {
            var freeWeight: CGFloat = 0
            for index in 0..<count where !fixed[index] { freeWeight += safeWeights[index] }
            guard freeWeight > 0 else { break }
            var clampedAny = false
            for index in 0..<count where !fixed[index] {
                let share = remainingSpace * (safeWeights[index] / freeWeight)
                if share < minimums[index] {
                    result[index] = minimums[index]
                    fixed[index] = true
                    remainingSpace = max(0, remainingSpace - minimums[index])
                    clampedAny = true
                }
            }
            if !clampedAny {
                for index in 0..<count where !fixed[index] {
                    result[index] = remainingSpace * (safeWeights[index] / freeWeight)
                }
                break
            }
        }

        // Snap edges to whole points so adjacent tiles leave an exact gap with zero seams.
        var rounded = result.map { max(1, $0.rounded()) }
        let delta = Int(usable.rounded()) - Int(rounded.reduce(0, +))
        if delta != 0, !rounded.isEmpty {
            rounded[rounded.count - 1] = max(1, rounded[rounded.count - 1] + CGFloat(delta))
        }
        return rounded
    }

    private func minimumLength(
        of node: Node, axis: TilingSplitAxis, gap: CGFloat, minimumSizes: [TilingSlotID: CGSize]
    ) -> CGFloat {
        switch node {
        case .leaf(let slot):
            let appMin = minimumSizes[slot].map { axis == .horizontal ? $0.width : $0.height } ?? 0
            return max(Self.minimumTileLength, appMin)
        case .split(let splitAxis, _, let children):
            guard !children.isEmpty else { return Self.minimumTileLength }
            let childMins = children.map {
                minimumLength(of: $0.node, axis: axis, gap: gap, minimumSizes: minimumSizes)
            }
            if splitAxis == axis {
                return childMins.reduce(0, +) + gap * CGFloat(max(0, children.count - 1))
            }
            return childMins.max() ?? Self.minimumTileLength
        }
    }

    private func snapRect(_ rect: CGRect) -> CGRect {
        let minX = rect.minX.rounded()
        let minY = rect.minY.rounded()
        let maxX = rect.maxX.rounded()
        let maxY = rect.maxY.rounded()
        return CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
    }

    private func collectSlots(_ node: Node, into out: inout [TilingSlotID]) {
        switch node {
        case .leaf(let slot): out.append(slot)
        case .split(_, _, let children):
            for branch in children { collectSlots(branch.node, into: &out) }
        }
    }

    private func containsSlot(_ slot: TilingSlotID, in node: Node) -> Bool {
        switch node {
        case .leaf(let id): id == slot
        case .split(_, _, let children): children.contains { containsSlot(slot, in: $0.node) }
        }
    }

    private func averageWeight(_ branches: [Branch]) -> CGFloat {
        guard !branches.isEmpty else { return 1 }
        return branches.reduce(0) { $0 + $1.weight } / CGFloat(branches.count)
    }

    private func splitLeaf(
        _ node: Node, target: TilingSlotID, newSlot: TilingSlotID, axis: TilingSplitAxis,
        origin: TilingSplitOrigin
    ) -> Node {
        switch node {
        case .leaf(let id) where id == target:
            return .split(
                axis: axis, origin: origin,
                children: [Branch(weight: 1, node: .leaf(id)), Branch(weight: 1, node: .leaf(newSlot))])
        case .leaf:
            return node
        case .split(let splitAxis, let splitOrigin, let children):
            return .split(
                axis: splitAxis, origin: splitOrigin,
                children: children.map {
                    Branch(
                        weight: $0.weight,
                        node: splitLeaf($0.node, target: target, newSlot: newSlot, axis: axis, origin: origin))
                })
        }
    }

    private func appendSibling(in node: Node, nextTo target: TilingSlotID, newSlot: TilingSlotID) -> Node? {
        guard case .split(let axis, let origin, var children) = node else { return nil }
        if let index = children.firstIndex(where: {
            if case .leaf(let id) = $0.node { return id == target }
            return false
        }) {
            let weight = averageWeight(children)
            children.insert(Branch(weight: weight, node: .leaf(newSlot)), at: index + 1)
            return .split(axis: axis, origin: origin, children: children)
        }
        for index in children.indices {
            if let updated = appendSibling(in: children[index].node, nextTo: target, newSlot: newSlot) {
                children[index].node = updated
                return .split(axis: axis, origin: origin, children: children)
            }
        }
        return nil
    }

    private func removeSlot(from node: Node, target: TilingSlotID) -> Node? {
        switch node {
        case .leaf(let id):
            return id == target ? nil : node
        case .split(let axis, let origin, let children):
            var kept: [Branch] = []
            for branch in children {
                if let updated = removeSlot(from: branch.node, target: target) {
                    kept.append(Branch(weight: branch.weight, node: updated))
                }
            }
            if kept.isEmpty { return nil }
            if kept.count == 1 { return kept[0].node }
            return .split(axis: axis, origin: origin, children: kept)
        }
    }

    private func reorientAutomaticSplits(_ node: Node, in rect: CGRect, gap: CGFloat) -> Node {
        guard case .split(let axis, let origin, let children) = node else { return node }
        let nextAxis = origin == .automatic ? TilingSplitAxis.longerSide(of: rect.size) : axis
        let totalAxis = nextAxis == .horizontal ? rect.width : rect.height
        let usable = max(1, totalAxis - gap * CGFloat(max(0, children.count - 1)))
        let totalWeight = max(0.001, children.reduce(0) { $0 + max(0.001, $1.weight) })
        var cursor = nextAxis == .horizontal ? rect.minX : rect.minY
        let updated = children.map { branch -> Branch in
            let share = usable * (max(0.001, branch.weight) / totalWeight)
            let childRect: CGRect =
                nextAxis == .horizontal
                ? CGRect(x: cursor, y: rect.minY, width: share, height: rect.height)
                : CGRect(x: rect.minX, y: cursor, width: rect.width, height: share)
            cursor += share + gap
            return Branch(
                weight: branch.weight,
                node: reorientAutomaticSplits(branch.node, in: childRect, gap: gap))
        }
        return .split(axis: nextAxis, origin: origin, children: updated)
    }

    private func balanceParent(of slot: TilingSlotID, in node: Node) -> Node? {
        guard case .split(let axis, let origin, var children) = node else { return nil }
        if children.contains(where: {
            if case .leaf(let id) = $0.node { return id == slot }
            return false
        }) {
            let balanced = children.map { Branch(weight: 1, node: $0.node) }
            return .split(axis: axis, origin: origin, children: balanced)
        }
        for index in children.indices {
            if let updated = balanceParent(of: slot, in: children[index].node) {
                children[index].node = updated
                return .split(axis: axis, origin: origin, children: children)
            }
        }
        return nil
    }

    private func resizeImmediateParent(
        of slot: TilingSlotID, delta: CGFloat, in node: Node, rect: CGRect, gap: CGFloat,
        minimumSizes: [TilingSlotID: CGSize]
    ) -> Node? {
        guard case .split(let axis, let origin, var children) = node, children.count >= 2 else {
            return nil
        }
        if let index = children.firstIndex(where: {
            if case .leaf(let id) = $0.node { return id == slot }
            return false
        }) {
            let totalAxis = axis == .horizontal ? rect.width : rect.height
            let usable = max(1, totalAxis - gap * CGFloat(children.count - 1))
            let mins = children.map {
                minimumLength(of: $0.node, axis: axis, gap: gap, minimumSizes: minimumSizes)
            }
            let currentLengths = distribute(usable: usable, weights: children.map(\.weight), minimums: mins)
            let desired = currentLengths[index] + delta
            let updatedLengths = redistribute(
                lengths: currentLengths, minimums: mins, targetIndex: index, desiredLength: desired,
                usable: usable)
            for idx in children.indices {
                children[idx].weight = max(0.01, updatedLengths[idx] / usable)
            }
            return .split(axis: axis, origin: origin, children: children)
        }
        let totalAxis = axis == .horizontal ? rect.width : rect.height
        let usable = max(1, totalAxis - gap * CGFloat(children.count - 1))
        let mins = children.map {
            minimumLength(of: $0.node, axis: axis, gap: gap, minimumSizes: minimumSizes)
        }
        let lengths = distribute(usable: usable, weights: children.map(\.weight), minimums: mins)
        var cursor = axis == .horizontal ? rect.minX : rect.minY
        for index in children.indices {
            let length = lengths[index]
            let childRect: CGRect =
                axis == .horizontal
                ? CGRect(x: cursor, y: rect.minY, width: length, height: rect.height)
                : CGRect(x: rect.minX, y: cursor, width: rect.width, height: length)
            cursor += length + gap
            if let updated = resizeImmediateParent(
                of: slot, delta: delta, in: children[index].node, rect: childRect, gap: gap,
                minimumSizes: minimumSizes)
            {
                children[index].node = updated
                return .split(axis: axis, origin: origin, children: children)
            }
        }
        return nil
    }

    private func resizeNearestAxisSplit(
        of slot: TilingSlotID, axis targetAxis: TilingSplitAxis, targetPoints: CGFloat,
        in node: Node, rect: CGRect, gap: CGFloat, minimumSizes: [TilingSlotID: CGSize]
    ) -> Node? {
        guard case .split(let axis, let origin, var children) = node, children.count >= 2 else {
            return nil
        }
        let totalAxis = axis == .horizontal ? rect.width : rect.height
        let usable = max(1, totalAxis - gap * CGFloat(children.count - 1))
        let mins = children.map {
            minimumLength(of: $0.node, axis: axis, gap: gap, minimumSizes: minimumSizes)
        }
        let lengths = distribute(usable: usable, weights: children.map(\.weight), minimums: mins)
        var cursor = axis == .horizontal ? rect.minX : rect.minY
        for index in children.indices {
            let length = lengths[index]
            let childRect: CGRect =
                axis == .horizontal
                ? CGRect(x: cursor, y: rect.minY, width: length, height: rect.height)
                : CGRect(x: rect.minX, y: cursor, width: rect.width, height: length)
            cursor += length + gap
            if containsSlot(slot, in: children[index].node) {
                if let deeper = resizeNearestAxisSplit(
                    of: slot, axis: targetAxis, targetPoints: targetPoints,
                    in: children[index].node, rect: childRect, gap: gap, minimumSizes: minimumSizes)
                {
                    children[index].node = deeper
                    return .split(axis: axis, origin: origin, children: children)
                }
                guard axis == targetAxis else { return nil }
                let updatedLengths = redistribute(
                    lengths: lengths, minimums: mins, targetIndex: index,
                    desiredLength: targetPoints, usable: usable)
                for idx in children.indices {
                    children[idx].weight = max(0.01, updatedLengths[idx] / usable)
                }
                return .split(axis: axis, origin: origin, children: children)
            }
        }
        return nil
    }

    private func redistribute(
        lengths: [CGFloat], minimums: [CGFloat], targetIndex: Int, desiredLength: CGFloat,
        usable: CGFloat
    ) -> [CGFloat] {
        var result = lengths
        let othersMin = minimums.enumerated().filter { $0.offset != targetIndex }.reduce(0) { $0 + $1.element }
        let maxAllowed = max(minimums[targetIndex], usable - othersMin)
        let clamped = min(max(desiredLength, minimums[targetIndex]), maxAllowed)
        result[targetIndex] = clamped

        let remainingForOthers = max(0, usable - clamped)
        let currentOthers = lengths.enumerated().filter { $0.offset != targetIndex }.reduce(0) { $0 + $1.element }
        var otherIndices = Array(lengths.indices.filter { $0 != targetIndex })
        var pool = remainingForOthers
        var fixed = Set<Int>()
        while !otherIndices.isEmpty {
            let free = otherIndices.filter { !fixed.contains($0) }
            guard !free.isEmpty else { break }
            let weightSum = free.reduce(CGFloat(0)) {
                $0 + max(1, currentOthers > 0 ? lengths[$1] : 1)
            }
            var clampedAny = false
            for idx in free {
                let share = pool * (max(1, currentOthers > 0 ? lengths[idx] : 1) / weightSum)
                if share < minimums[idx] {
                    result[idx] = minimums[idx]
                    fixed.insert(idx)
                    pool = max(0, pool - minimums[idx])
                    clampedAny = true
                }
            }
            if !clampedAny {
                for idx in free {
                    result[idx] = pool * (max(1, currentOthers > 0 ? lengths[idx] : 1) / weightSum)
                }
                break
            }
            otherIndices = free
        }
        return result
    }

    private func moveWithinMatchingSplit(
        _ slot: TilingSlotID, direction: TilingDirection, in node: Node
    ) -> Node? {
        guard case .split(let axis, let origin, var children) = node else { return nil }
        for index in children.indices {
            if let deeper = moveWithinMatchingSplit(slot, direction: direction, in: children[index].node) {
                children[index].node = deeper
                return .split(axis: axis, origin: origin, children: children)
            }
        }
        guard axis == direction.axis,
            let index = children.firstIndex(where: { containsSlot(slot, in: $0.node) })
        else { return nil }
        let neighborIndex = direction.isPositive ? index + 1 : index - 1
        guard children.indices.contains(neighborIndex) else { return nil }
        children.swapAt(index, neighborIndex)
        return .split(axis: axis, origin: origin, children: children)
    }

    private func swapLeaves(_ node: Node, first: TilingSlotID, second: TilingSlotID) -> Node {
        switch node {
        case .leaf(let id) where id == first: return .leaf(second)
        case .leaf(let id) where id == second: return .leaf(first)
        case .leaf: return node
        case .split(let axis, let origin, let children):
            return .split(
                axis: axis, origin: origin,
                children: children.map {
                    Branch(weight: $0.weight, node: swapLeaves($0.node, first: first, second: second))
                })
        }
    }

    private func nestLeaf(
        _ node: Node, target: TilingSlotID, inserted: TilingSlotID, side: TilingDirection
    ) -> Node {
        switch node {
        case .leaf(let id) where id == target:
            let existing = Branch(weight: 1, node: .leaf(id))
            let added = Branch(weight: 1, node: .leaf(inserted))
            let branches = side.isPositive ? [existing, added] : [added, existing]
            return .split(axis: side.axis, origin: .user, children: branches)
        case .leaf:
            return node
        case .split(let axis, let origin, let children):
            return .split(
                axis: axis, origin: origin,
                children: children.map {
                    Branch(
                        weight: $0.weight,
                        node: nestLeaf($0.node, target: target, inserted: inserted, side: side))
                })
        }
    }
}
