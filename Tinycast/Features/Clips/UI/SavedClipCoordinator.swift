import AppKit

@MainActor
@Observable
final class SavedClipCoordinator {
    let store: SavedClipStore
    private(set) var editor: SavedClipEditorSession?
    var filter: SavedClipFilter = .all
    var collection: String?
    private(set) var filterMenuRequest = 0
    private unowned let core: AppCore
    @ObservationIgnored private var mutation: Task<Void, Never>?

    init(store: SavedClipStore, core: AppCore) {
        self.store = store
        self.core = core
    }

    func openLibrary() {
        filter = .all
        collection = nil
        core.paletteCoordinator.showPalette(mode: .clips)
    }

    func preview(_ id: UUID) throws {
        let clips = SavedClip.matching(store.clips, query: "")
        guard let index = clips.firstIndex(where: { $0.id == id }) else { throw SavedClipError.staleClip }
        filter = .all
        collection = nil
        core.paletteCoordinator.showPalette(mode: .clips)
        core.palette.query = ""
        core.palette.selection = index
        core.palette.preserveSelection()
    }

    func requestFilterMenu() { filterMenuRequest += 1 }

    func siriRecord(for clip: SavedClip) -> SiriRecord? {
        guard !clip.isTrashed, core.siriSettings.allowsClip(collection: clip.collection) else { return nil }
        return core.clipIntelligence.record(for: clip)
    }

    func loadLibrary() async {
        guard !store.isLoaded else { return }
        do { try await store.load() } catch is CancellationError {
        } catch { core.showMessage(error.localizedDescription, tone: .danger) }
    }

    func createClip(fromClipboard: Bool = false) {
        let session = SavedClipEditorSession()
        if fromClipboard { captureClipboard(into: session) }
        editor = session
        core.paletteCoordinator.showPalette(mode: .clipEditor)
    }

    func editClip(_ clip: SavedClip) {
        guard !clip.isTrashed else { return }
        editor = SavedClipEditorSession(clip: clip)
        core.paletteCoordinator.showPalette(mode: .clipEditor)
    }

    func reviewOrganization(
        original: SavedClip, draft: SavedClip, permitsSave: @escaping @MainActor @Sendable () -> Bool
    ) throws {
        guard editor == nil else { throw SavedClipError.busy }
        guard store.clips.contains(original), !original.isTrashed else { throw SavedClipError.staleClip }
        let session = SavedClipEditorSession(clip: original)
        session.collection = draft.collection
        session.tags = draft.tags.joined(separator: ", ")
        session.focusedField = .collection
        session.permitsSave = permitsSave
        session.reviewMessage = String(localized: "Review the suggested collection and tags, then save to apply.")
        editor = session
        core.paletteCoordinator.showPalette(mode: .clipEditor)
    }

    private func captureClipboard(into session: SavedClipEditorSession) {
        let pasteboard = NSPasteboard.general
        if let types = pasteboard.types,
            !Set(types).isDisjoint(with: ClipboardManager.sensitiveTypes)
        {
            session.errorMessage = String(localized: "Protected clipboard content cannot be saved.")
            return
        }
        let files = PasteboardFiles.urls(on: pasteboard, limit: 2) { _ in true }
        if let first = files.first {
            guard files.count == 1 else {
                session.errorMessage = String(localized: "Copy one file at a time to save it as a clip.")
                return
            }
            session.attachment = .file(first)
            session.attachmentName = first.lastPathComponent
            return
        }
        for (type, filename) in [(NSPasteboard.PasteboardType.png, "Clipboard.png"), (.tiff, "Clipboard.tiff")] {
            if let data = pasteboard.data(forType: type) {
                guard data.count <= 40 * 1024 * 1024 else {
                    session.errorMessage = String(localized: "This clipboard image exceeds the 40 MB limit.")
                    return
                }
                session.attachment = .data(data, filename: filename, kind: .image)
                session.attachmentName = filename
                return
            }
        }
        session.text = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL) ?? ""
        if session.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            session.errorMessage = String(localized: "Copy text, a link, an image or a file before saving a clip.")
        }
    }

    func chooseAttachment() {
        guard let editor, !editor.isSaving else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Attach")
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, self.editor === editor else { return }
        editor.attachment = .file(url)
        editor.attachmentName = url.lastPathComponent
        editor.errorMessage = nil
    }

    func saveClip() {
        guard let editor, editor.canSave else { return }
        editor.errorMessage = nil
        editor.isSaving = true
    }

    func saveClip(_ session: SavedClipEditorSession) async {
        guard editor === session, session.isSaving else { return }
        defer { session.isSaving = false }
        do {
            try await store.load()
            try Task.checkCancellation()
            guard editor === session, core.palette.mode == .clipEditor else { return }
            if let permitsSave = session.permitsSave, !permitsSave() { throw SavedClipError.staleClip }
            _ = try await store.save(
                session.draft(now: Date()), replacing: session.original, attachment: session.attachment,
                permitsApply: session.permitsSave)
            guard !Task.isCancelled, editor === session, core.palette.mode == .clipEditor else { return }
            finishEditing()
            core.showMessage(String(localized: "Clip saved"))
        } catch is CancellationError {
        } catch {
            guard editor === session else { return }
            session.errorMessage = error.localizedDescription
        }
    }

    func cancelClipEditing() {
        guard editor?.isSaving != true, core.palette.mode == .clipEditor else { return }
        finishEditing()
    }

    private func finishEditing() {
        if !core.palette.pop(preservingSelection: true) {
            core.paletteCoordinator.hidePalette()
            core.palette.prepare(mode: .launcher)
        }
        editor = nil
    }

    func editorDidClose(_ session: SavedClipEditorSession) {
        if editor === session { editor = nil }
    }

    func open(_ clip: SavedClip) {
        guard !clip.isTrashed else { return }
        let attachmentURL = readableAttachment(for: clip)
        if clip.attachment != nil, attachmentURL == nil {
            core.showMessage(SavedClipError.invalidAttachment.localizedDescription, tone: .danger)
            return
        }
        guard let url = attachmentURL ?? clip.linkURL else {
            copy(clip)
            return
        }
        if NSWorkspace.shared.open(url) {
            core.paletteCoordinator.hidePalette(restoreFocus: false)
        } else {
            core.showMessage(String(localized: "Couldn’t open clip"), tone: .danger)
        }
    }

    func copy(_ clip: SavedClip) {
        let attachmentURL = readableAttachment(for: clip)
        if clip.attachment != nil, attachmentURL == nil {
            core.showMessage(SavedClipError.invalidAttachment.localizedDescription, tone: .danger)
            return
        }
        let copied: Bool
        if let url = attachmentURL {
            core.clipboardManager.prepareForTinycastPasteboardMutation()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            copied = pasteboard.writeObjects([url as NSURL])
            if copied { pasteboard.setData(Data(), forType: ClipboardManager.internalType) }
        } else {
            copied = Paster.copyPlainText(clip.text)
        }
        core.showMessage(
            copied ? String(localized: "Clip copied") : String(localized: "Couldn’t copy clip"),
            tone: copied ? .success : .danger)
        if copied { core.paletteCoordinator.hidePalette(restoreFocus: false) }
    }

    private func readableAttachment(for clip: SavedClip) -> URL? {
        guard let url = store.attachmentURL(for: clip),
            FileManager.default.isReadableFile(atPath: url.path)
        else { return nil }
        return url
    }

    func toggleFavorite(_ clip: SavedClip) {
        mutate { try await self.store.setFavorite(id: clip.id, isFavorite: !clip.isFavorite, now: Date()) }
    }

    func trash(_ clip: SavedClip) {
        mutate { try await self.store.trash(id: clip.id, now: Date()) }
    }

    func restore(_ clip: SavedClip) {
        mutate { try await self.store.restore(id: clip.id, now: Date()) }
    }

    private func mutate(_ operation: @escaping @MainActor () async throws -> Void) {
        guard mutation == nil else { return }
        mutation = Task { [weak self] in
            guard let self else { return }
            defer { mutation = nil }
            do { try await operation() } catch is CancellationError {
            } catch { core.showMessage(error.localizedDescription, tone: .danger) }
        }
    }

    func stop() {
        mutation?.cancel()
        mutation = nil
        editor = nil
    }
}
