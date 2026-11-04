import Foundation

struct ClipEvidenceScope: Equatable, Sendable {
    let allowedClipIDs: Set<UUID>

    func permits(_ clip: SavedClip) -> Bool {
        !clip.isTrashed && allowedClipIDs.contains(clip.id)
    }
}
