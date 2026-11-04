import Foundation
import Observation

@MainActor
@Observable
final class SiriSettingsStore {
    private let defaults: UserDefaults
    var onChange: (() -> Void)?
    private(set) var clipScopeRevision = 0
    var enabled: Bool { didSet { persistClip("siriEnabled", enabled, oldValue) } }
    var shareNotes: Bool { didSet { persist("siriShareNotes", shareNotes, oldValue) } }
    var shareClips: Bool { didSet { persistClip("siriShareClips", shareClips, oldValue) } }
    var shareRecordings: Bool { didSet { persist("siriShareRecordings", shareRecordings, oldValue) } }
    var shareAllClipCollections: Bool {
        didSet { persistClip("siriShareAllClipCollections", shareAllClipCollections, oldValue) }
    }
    var indexClipBody: Bool { didSet { persistClip("siriIndexClipBody", indexClipBody, oldValue) } }
    var clipCollections: [String] {
        didSet {
            guard clipCollections != oldValue else { return }
            defaults.set(clipCollections, forKey: "siriClipCollections")
            clipScopeRevision &+= 1
            onChange?()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: "siriEnabled")
        shareNotes = defaults.bool(forKey: "siriShareNotes")
        shareClips = defaults.bool(forKey: "siriShareClips")
        shareRecordings = defaults.bool(forKey: "siriShareRecordings")
        shareAllClipCollections = defaults.bool(forKey: "siriShareAllClipCollections")
        indexClipBody = defaults.bool(forKey: "siriIndexClipBody")
        clipCollections = defaults.stringArray(forKey: "siriClipCollections") ?? []
    }

    func allows(_ category: SiriCategory) -> Bool {
        guard enabled else { return false }
        switch category {
        case .notes: return shareNotes
        case .clips: return shareClips
        case .recordings: return shareRecordings
        case .launcher: return true
        }
    }

    func allowsClip(collection: String) -> Bool {
        allows(.clips) && (shareAllClipCollections || clipCollections.contains(collection))
    }

    func setClipCollection(_ collection: String, shared: Bool) {
        var selected = Set(clipCollections)
        if shared { selected.insert(collection) } else { selected.remove(collection) }
        clipCollections = selected.sorted()
    }

    private func persistClip(_ key: String, _ value: Bool, _ previous: Bool) {
        guard value != previous else { return }
        clipScopeRevision &+= 1
        persist(key, value, previous)
    }

    private func persist(_ key: String, _ value: Bool, _ previous: Bool) {
        guard value != previous else { return }
        defaults.set(value, forKey: key)
        onChange?()
    }
}
