import Foundation
import Observation

@MainActor
@Observable
final class SavedClipStore {
    private(set) var clips: [SavedClip] = []
    private(set) var isLoaded = false
    private(set) var isBusy = false
    private(set) var errorMessage: String?
    @ObservationIgnored private let repository: SavedClipRepository
    @ObservationIgnored private var snapshot = SavedClipRepository.Snapshot(clips: [], data: nil)

    init(root: URL) {
        repository = SavedClipRepository(root: root.standardizedFileURL.resolvingSymlinksInPath())
    }

    func load() async throws {
        guard !isLoaded else { return }
        try await reload()
    }

    func readOnlyClips() async throws -> [SavedClip] {
        try await repository.load().clips
    }

    func reload() async throws {
        guard !isBusy else { throw SavedClipError.busy }
        isBusy = true
        defer { isBusy = false }
        do {
            let loaded = try await repository.load()
            try Task.checkCancellation()
            snapshot = loaded
            clips = loaded.clips
            isLoaded = true
            errorMessage = nil
        } catch {
            if !(error is CancellationError) {
                isLoaded = false
                errorMessage = error.localizedDescription
            }
            throw error
        }
    }

    @discardableResult
    func save(
        _ draft: SavedClip, replacing original: SavedClip?, attachment: SavedClipAttachmentInput? = nil,
        permitsApply: (@MainActor @Sendable () -> Bool)? = nil
    ) async throws -> SavedClip {
        if !isLoaded { try await load() }
        guard !isBusy else { throw SavedClipError.busy }
        isBusy = true
        defer { isBusy = false }
        do {
            let saved = try await repository.save(
                draft, replacing: original, attachment: attachment, in: snapshot, permitsApply: permitsApply)
            snapshot = saved
            clips = saved.clips
            errorMessage = nil
            guard let clip = saved.clips.first(where: { $0.id == draft.id }) else { throw SavedClipError.staleClip }
            return clip
        } catch {
            if !(error is CancellationError) {
                errorMessage = error.localizedDescription
                if error as? SavedClipError == .libraryChanged { isLoaded = false }
            }
            throw error
        }
    }

    func setFavorite(id: UUID, isFavorite: Bool, now: Date) async throws {
        guard let original = clips.first(where: { $0.id == id }) else { throw SavedClipError.staleClip }
        var draft = original
        draft.isFavorite = isFavorite
        draft.updatedAt = now
        try await save(draft, replacing: original)
    }

    func trash(id: UUID, now: Date) async throws {
        guard let original = clips.first(where: { $0.id == id }) else { throw SavedClipError.staleClip }
        var draft = original
        draft.trashedAt = now
        draft.updatedAt = now
        try await save(draft, replacing: original)
    }

    func restore(id: UUID, now: Date) async throws {
        guard let original = clips.first(where: { $0.id == id }) else { throw SavedClipError.staleClip }
        var draft = original
        draft.trashedAt = nil
        draft.updatedAt = now
        try await save(draft, replacing: original)
    }

    func attachmentURL(for clip: SavedClip) -> URL? {
        guard let attachment = clip.attachment else { return nil }
        return try? repository.attachmentURL(attachment)
    }
}
