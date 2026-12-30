import Foundation

/// Process launch flags. Test and screenshot switches exist only in Debug.
enum LaunchFlags {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static var uiTesting: Bool {
        #if DEBUG
        arguments.contains("--ui-testing")
        #else
        false
        #endif
    }

    static var freshAccess: Bool {
        #if DEBUG
        arguments.contains("--fresh-access")
        #else
        false
        #endif
    }

    static var keepViewSettings: Bool {
        #if DEBUG
        arguments.contains("--keep-view-settings")
        #else
        false
        #endif
    }

    static var screenshotDemo: Bool {
        #if DEBUG
        arguments.contains("--screenshot-demo")
        #else
        false
        #endif
    }

    static var skipsAutosave: Bool {
        uiTesting || freshAccess || screenshotDemo
    }
}
