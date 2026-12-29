import Foundation
import os

enum LaunchTimer {
    /// Cold start budget from process main to a visible window. See ADR 0001.
    static let coldStartBudgetMilliseconds = 500.0
    private static var start = CFAbsoluteTimeGetCurrent()
    private static var marked = false

    static func markProcessMain() {
        start = CFAbsoluteTimeGetCurrent()
    }

    static func markWindowVisible() {
        guard !marked else { return }
        marked = true
        let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
        Logger(subsystem: "app.wayfinder.macos", category: "launch")
            .notice("Window visible in \(Int(elapsed), privacy: .public) ms")
    }
}

extension Notification.Name {
    static let wayfinderViewSettingsChanged = Notification.Name("wayfinder.viewSettingsChanged")
    static let wayfinderFolderAccessChanged = Notification.Name("wayfinder.folderAccessChanged")
}
