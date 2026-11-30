// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import CoreGraphics
import Foundation

/// Pure directional focus and cross-display navigation over tiled and floating windows.
enum TilingNavigation {
    struct TileCandidate: Equatable, Sendable {
        var workspace: TilingWorkspaceID
        var slot: TilingSlotID
        var frame: CGRect
        var displayUUID: String
    }

    /// Selects the next tile in `direction`, honoring recent-focus tie-breaking among bordering tiles.
    static func directionalTarget(
        from current: TileCandidate,
        direction: TilingDirection,
        candidates: [TileCandidate],
        recentOrder: [TilingSlotID],
        prefersRecentFocus: Bool
    ) -> TileCandidate? {
        let sameDisplay = candidates.filter {
            $0.displayUUID == current.displayUUID && $0.slot != current.slot
        }
        if let local = pickBest(
            from: current.frame, direction: direction, among: sameDisplay,
            recentOrder: recentOrder, prefersRecentFocus: prefersRecentFocus)
        {
            return local
        }
        let otherDisplays = candidates.filter { $0.displayUUID != current.displayUUID }
        return pickCrossDisplay(from: current.frame, direction: direction, among: otherDisplays)
    }

    /// Picks a target tile on an adjacent display when navigating from an empty workspace.
    static func crossDisplayTarget(
        fromDisplayBounds origin: CGRect,
        direction: TilingDirection,
        candidates: [TileCandidate]
    ) -> TileCandidate? {
        pickCrossDisplay(from: origin, direction: direction, among: candidates)
    }

    /// Steps through Fullscreen Layout's linear tile stack, returning nil past either end.
    static func fullscreenStackStep(
        from current: TilingSlotID,
        direction: TilingDirection,
        tileOrder: [TilingSlotID]
    ) -> TilingSlotID? {
        guard let index = tileOrder.firstIndex(of: current) else { return nil }
        let step = (direction == .right || direction == .down) ? 1 : -1
        let targetIndex = index + step
        guard tileOrder.indices.contains(targetIndex) else { return nil }
        return tileOrder[targetIndex]
    }

    /// Wraps forward or backward through a workspace's tiles in stable order, then floating windows.
    static func cycleWindow<ID: Equatable>(
        current: ID?, ordered: [ID], backwards: Bool
    ) -> ID? {
        guard !ordered.isEmpty else { return nil }
        guard let current, let index = ordered.firstIndex(of: current) else {
            return backwards ? ordered.last : ordered.first
        }
        let step = backwards ? -1 : 1
        let nextIndex = (index + step + ordered.count) % ordered.count
        return ordered[nextIndex]
    }

    private static func pickBest(
        from origin: CGRect,
        direction: TilingDirection,
        among candidates: [TileCandidate],
        recentOrder: [TilingSlotID],
        prefersRecentFocus: Bool
    ) -> TileCandidate? {
        let scored: [(candidate: TileCandidate, primaryGap: CGFloat, overlap: CGFloat, centerDist: CGFloat)] =
            candidates.compactMap { candidate in
                guard let metrics = directionalMetrics(from: origin, to: candidate.frame, direction: direction),
                    metrics.overlap >= 1
                else { return nil }
                return (candidate, metrics.primaryGap, metrics.overlap, metrics.centerDist)
            }
        guard !scored.isEmpty else { return nil }
        let nearestGap = scored.map(\.primaryGap).min() ?? 0
        // Bordering tiles share the nearest edge band (within tolerance for gaps/rounding).
        let bordering = scored.filter { $0.primaryGap <= nearestGap + 4 }
        if prefersRecentFocus, bordering.count > 1 {
            let recencyRank = Dictionary(
                uniqueKeysWithValues: recentOrder.enumerated().map { ($0.element, $0.offset) })
            if let mostRecent = bordering
                .filter({ recencyRank[$0.candidate.slot] != nil })
                .min(by: { (recencyRank[$0.candidate.slot] ?? Int.max) < (recencyRank[$1.candidate.slot] ?? Int.max) })
            {
                return mostRecent.candidate
            }
        }
        return bordering.min { lhs, rhs in
            if abs(lhs.primaryGap - rhs.primaryGap) > 1 { return lhs.primaryGap < rhs.primaryGap }
            if abs(lhs.centerDist - rhs.centerDist) > 1 { return lhs.centerDist < rhs.centerDist }
            return lhs.overlap > rhs.overlap
        }?.candidate
    }

    private static func pickCrossDisplay(
        from origin: CGRect,
        direction: TilingDirection,
        among candidates: [TileCandidate]
    ) -> TileCandidate? {
        let forward = candidates.compactMap { candidate -> (TileCandidate, CGFloat, CGFloat)? in
            guard let metrics = directionalMetrics(from: origin, to: candidate.frame, direction: direction)
            else { return nil }
            let perpOffset = perpendicularDistance(from: origin, to: candidate.frame, axis: direction.axis)
            return (candidate, metrics.primaryGap, perpOffset)
        }
        return forward.min { lhs, rhs in
            if abs(lhs.1 - rhs.1) > 4 { return lhs.1 < rhs.1 }
            return lhs.2 < rhs.2
        }?.0
    }

    private static func directionalMetrics(
        from origin: CGRect, to target: CGRect, direction: TilingDirection
    ) -> (primaryGap: CGFloat, overlap: CGFloat, centerDist: CGFloat)? {
        let primaryGap: CGFloat
        let overlap: CGFloat
        let centerDist: CGFloat
        switch direction {
        case .left:
            guard target.midX < origin.midX - 1 else { return nil }
            primaryGap = max(0, origin.minX - target.maxX)
            overlap = min(origin.maxY, target.maxY) - max(origin.minY, target.minY)
            centerDist = abs(origin.midY - target.midY)
        case .right:
            guard target.midX > origin.midX + 1 else { return nil }
            primaryGap = max(0, target.minX - origin.maxX)
            overlap = min(origin.maxY, target.maxY) - max(origin.minY, target.minY)
            centerDist = abs(origin.midY - target.midY)
        case .up:
            guard target.midY < origin.midY - 1 else { return nil }
            primaryGap = max(0, origin.minY - target.maxY)
            overlap = min(origin.maxX, target.maxX) - max(origin.minX, target.minX)
            centerDist = abs(origin.midX - target.midX)
        case .down:
            guard target.midY > origin.midY + 1 else { return nil }
            primaryGap = max(0, target.minY - origin.maxY)
            overlap = min(origin.maxX, target.maxX) - max(origin.minX, target.minX)
            centerDist = abs(origin.midX - target.midX)
        }
        return (primaryGap, overlap, centerDist)
    }

    private static func perpendicularDistance(
        from origin: CGRect, to target: CGRect, axis: TilingSplitAxis
    ) -> CGFloat {
        switch axis {
        case .horizontal: abs(origin.midY - target.midY)
        case .vertical: abs(origin.midX - target.midX)
        }
    }
}
