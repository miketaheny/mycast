import Foundation

struct WindowPlacementSession {
    private(set) var generation = 0
    private(set) var configuration: WindowPlacementConfiguration?

    @discardableResult
    mutating func suspend() -> Int {
        generation += 1
        configuration = nil
        return generation
    }

    @discardableResult
    mutating func settle(_ configuration: WindowPlacementConfiguration, generation: Int) -> Bool {
        guard self.generation == generation, !configuration.displays.isEmpty else { return false }
        self.configuration = configuration
        return true
    }

    func permits(_ configuration: WindowPlacementConfiguration, generation: Int) -> Bool {
        self.generation == generation && self.configuration == configuration
    }
}
