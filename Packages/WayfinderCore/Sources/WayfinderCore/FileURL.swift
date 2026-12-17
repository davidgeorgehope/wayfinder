import Foundation

extension URL {
    /// Path identity for navigation and bookmark coverage.
    ///
    /// `standardizedFileURL` resolves `.` / `..` and symlinks that exist, so
    /// `/tmp` and `/private/tmp` compare as one location on macOS.
    public var canonicalForNavigation: URL {
        standardizedFileURL
    }

    public func representsSameLocation(as other: URL) -> Bool {
        canonicalForNavigation.path == other.canonicalForNavigation.path
    }

    public func isDescendantOfLocation(_ ancestor: URL) -> Bool {
        let root = ancestor.canonicalForNavigation.path
        let path = canonicalForNavigation.path
        if path == root { return false }
        if root == "/" { return path.hasPrefix("/") && path != "/" }
        return path.hasPrefix(root + "/")
    }
}

public enum PathCoverage {
    /// Whether `candidate` is `root` or a directory inside it.
    /// `/Users/me` covers `/Users/me/Documents` and does not cover `/Users/me2`.
    public static func covers(root: URL, candidate: URL) -> Bool {
        if candidate.representsSameLocation(as: root) { return true }
        return candidate.isDescendantOfLocation(root)
    }
}
