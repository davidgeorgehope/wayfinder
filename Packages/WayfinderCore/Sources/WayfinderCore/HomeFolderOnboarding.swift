import Foundation

/// First-run Home access. The Mac App Store sandbox cannot read `/Users/<name>`
/// until the user grants that folder. One grant of the real home covers Desktop,
/// Documents, and Downloads.
public enum HomeFolderOnboarding {
    public static let homeGrantButtonTitle = "Grant access to your Home folder"
    public static let otherFolderGrantButtonTitle = "Grant Folder Access…"

    public static func needsHomeGrant(access: FileAccess, home: URL) -> Bool {
        access.accessStatus(for: home.canonicalForNavigation) != .granted
    }

    public static func grantButtonTitle(for url: URL, home: URL) -> String {
        if url.representsSameLocation(as: home) {
            return homeGrantButtonTitle
        }
        return otherFolderGrantButtonTitle
    }

    /// Directory the Open panel should start in when granting Home.
    /// A sandbox container path is replaced with the real `/Users/<name>` home.
    public static func openPanelDirectory(forHome home: URL) -> URL {
        if RealHomeDirectory.isSandboxContainerHome(home.path) {
            return RealHomeDirectory.resolve()
        }
        return home.canonicalForNavigation
    }

    /// Directory the Open panel should start in for a grant of `pending`.
    public static func openPanelDirectory(pending: URL, home: URL) -> URL {
        if pending.representsSameLocation(as: home) || RealHomeDirectory.isSandboxContainerHome(pending.path) {
            return openPanelDirectory(forHome: home)
        }
        return pending.canonicalForNavigation
    }
}
