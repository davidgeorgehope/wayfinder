import AppKit
import WayfinderCore

/// Side mouse buttons go Back and Forward for the whole window.
/// `NSView` does not forward `otherMouseDown`, so the window claims buttons 3 and 4
/// before the hit view can drop them. Those are mouse buttons 4 and 5.
final class WayfinderWindow: NSWindow {
    var onSideBack: (() -> Void)?
    var onSideForward: (() -> Void)?

    static let uiTestSideBack = Notification.Name("app.wayfinder.uitest.sideBack")
    static let uiTestSideForward = Notification.Name("app.wayfinder.uitest.sideForward")

    /// UI tests cannot synthesize mouse buttons 4/5 on CI, so Debug UI-test
    /// launches also accept the same Back/Forward actions by notification.
    func installUITestSideButtonMonitor() {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("--ui-testing") else { return }
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(uiTestSideBack),
            name: Self.uiTestSideBack,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(uiTestSideForward),
            name: Self.uiTestSideForward,
            object: nil
        )
        #endif
    }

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

    @objc private func uiTestSideBack() {
        onSideBack?()
    }

    @objc private func uiTestSideForward() {
        onSideForward?()
    }
}
