import CoreGraphics

@MainActor
final class WindowPlacementDisplayMonitor {
    var onChange: (() -> Void)?
    private var active = false

    private static let callback: CGDisplayReconfigurationCallBack = { _, _, context in
        guard let context else { return }
        let owner = Unmanaged<WindowPlacementDisplayMonitor>.fromOpaque(context).takeUnretainedValue()
        Task { @MainActor in
            guard owner.active else { return }
            owner.onChange?()
        }
    }

    func start() {
        guard !active else { return }
        active = CGDisplayRegisterReconfigurationCallback(
            Self.callback, Unmanaged.passUnretained(self).toOpaque()) == .success
    }

    func stop() {
        guard active else { return }
        active = false
        CGDisplayRemoveReconfigurationCallback(Self.callback, Unmanaged.passUnretained(self).toOpaque())
    }
}
