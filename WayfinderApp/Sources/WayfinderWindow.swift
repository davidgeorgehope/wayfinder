import AppKit

/// Side mouse buttons go Back and Forward for the whole window.
/// `NSView` does not forward `otherMouseDown`, so the window claims buttons 3 and 4
/// before the hit view can drop them. Button 3 is Back, button 4 is Forward.
final class WayfinderWindow: NSWindow {
    var onSideBack: (() -> Void)?
    var onSideForward: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .otherMouseDown, event.buttonNumber == 3 || event.buttonNumber == 4 {
            otherMouseDown(with: event)
            return
        }
        super.sendEvent(event)
    }

    override func otherMouseDown(with event: NSEvent) {
        switch event.buttonNumber {
        case 3:
            onSideBack?()
        case 4:
            onSideForward?()
        default:
            super.otherMouseDown(with: event)
        }
    }
}
