import AppKit

@MainActor
enum WindowPlacementDisplays {
    static func configuration() -> WindowPlacementConfiguration {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success else {
            return WindowPlacementConfiguration(displays: [])
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else {
            return WindowPlacementConfiguration(displays: [])
        }
        let displays = ids.prefix(Int(count)).compactMap { id -> WindowPlacementConfiguration.Display? in
            guard let uuid = AXScreens.uuid(of: id) else { return nil }
            let mode = CGDisplayCopyDisplayMode(id)
            let scale = mode.map { CGFloat($0.pixelWidth) / CGFloat(max(1, $0.width)) } ?? 1
            return WindowPlacementConfiguration.Display(
                uuid: uuid, frame: CGDisplayBounds(id), scale: scale,
                rotation: CGDisplayRotation(id), mirroredTo: AXScreens.uuid(of: CGDisplayMirrorsDisplay(id)))
        }
        return WindowPlacementConfiguration(displays: displays)
    }

}
