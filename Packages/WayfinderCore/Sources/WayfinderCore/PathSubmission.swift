import Foundation

public enum PathSubmissionOutcome: Equatable, Sendable {
    case openFolder(URL)
    case requestGrant(URL)
    case openFile(URL)
    case missing
}

/// What a typed path should do. A location the sandbox has not granted asks
/// for Grant Folder Access even when `fileExists` cannot see the folder.
public enum PathSubmission {
    public static func outcome(
        resolved: URL,
        access: AccessStatus,
        folderExists: Bool,
        fileExists: Bool
    ) -> PathSubmissionOutcome {
        let url = resolved.canonicalForNavigation
        if access == .needsGrant {
            if fileExists && !folderExists {
                let parent = url.deletingLastPathComponent().path
                return .requestGrant(URL(fileURLWithPath: parent).canonicalForNavigation)
            }
            return .requestGrant(url)
        }
        if folderExists || VolumePath.isExternal(url) {
            return .openFolder(url)
        }
        if fileExists {
            return .openFile(url)
        }
        return .missing
    }
}
