import Foundation
import OSLog

@MainActor
final class WindowPlacementStore {
    private let defaults: UserDefaults
    private let key = "windowPlacementMemory"
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Mycast", category: "window-placement")
    private(set) var memory: WindowPlacementMemory

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key) {
            do {
                memory = try JSONDecoder().decode(WindowPlacementMemory.self, from: data)
            } catch {
                memory = WindowPlacementMemory()
                logger.error("Could not read remembered window positions: \(error.localizedDescription)")
            }
        } else {
            memory = WindowPlacementMemory()
        }
    }

    func reload() {
        guard let data = defaults.data(forKey: key) else {
            memory = WindowPlacementMemory()
            return
        }
        if let decoded = try? JSONDecoder().decode(WindowPlacementMemory.self, from: data) {
            memory = decoded
        }
    }

    func remember(_ record: WindowPlacementMemory.Record, in configuration: WindowPlacementConfiguration) {
        memory.remember(record, in: configuration)
        do {
            defaults.set(try JSONEncoder().encode(memory), forKey: key)
        } catch {
            logger.error("Could not save remembered window positions: \(error.localizedDescription)")
        }
    }
}
