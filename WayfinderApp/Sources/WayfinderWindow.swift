import AppKit
import WayfinderCore

/// Side mouse buttons go Back and Forward for the whole window.
/// `NSView` does not forward `otherMouseDown`, so the window claims buttons 3 and 4
/// before the hit view can drop them. Those are mouse buttons 4 and 5.
final class WayfinderWindow: NSWindow {
    var onSideBack: (() -> Void)?
    var onSideForward: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .otherMouseDown, MouseNavigation.action(forButtonNumber: event.buttonNumber) != nil {
            otherMouseDown(with: event)
            return
        }
        super.sendEvent(event)
    }

    override func otherMouseDown(with event: NSEvent) {
        switch MouseNavigation.action(forButtonNumber: event.buttonNumber) {
        case .back:
            onSideBack?()
        case .forward:
            onSideForward?()
        default:
            super.otherMouseDown(with: event)
        }
    }
}
