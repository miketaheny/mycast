import Foundation
import Observation

@MainActor
@Observable
final class SiriSettingsStore {
    private let defaults: UserDefaults
    var onChange: (() -> Void)?
    var enabled: Bool { didSet { persist("siriEnabled", enabled, oldValue) } }
    var shareNotes: Bool { didSet { persist("siriShareNotes", shareNotes, oldValue) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: "siriEnabled")
        shareNotes = defaults.bool(forKey: "siriShareNotes")
    }

    func reload() {
        let nextEnabled = defaults.bool(forKey: "siriEnabled")
        if enabled != nextEnabled { enabled = nextEnabled }
        let nextShareNotes = defaults.bool(forKey: "siriShareNotes")
        if shareNotes != nextShareNotes { shareNotes = nextShareNotes }
    }

    func allows(_ category: SiriCategory) -> Bool {
        enabled && (category == .launcher || shareNotes)
    }

    private func persist(_ key: String, _ value: Bool, _ previous: Bool) {
        guard value != previous else { return }
        defaults.set(value, forKey: key)
        onChange?()
    }
}
