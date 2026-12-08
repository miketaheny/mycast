import CoreGraphics
import Foundation

struct WindowPlacementConfiguration: Codable, Equatable, Sendable {
    struct Display: Codable, Equatable, Sendable {
        var uuid: String
        var frame: CGRect
        var scale: CGFloat
        var rotation: Double
        var mirroredTo: String?
    }

    let displays: [Display]

    init(displays: [Display]) {
        self.displays = displays.sorted { $0.uuid < $1.uuid }
    }
}
