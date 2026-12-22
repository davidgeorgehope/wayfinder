import Darwin
import Foundation

/// The user's real home directory, `/Users/<name>`.
///
/// Inside the App Sandbox, `NSHomeDirectory()` and
/// `FileManager.homeDirectoryForCurrentUser` return the container
/// `~/Library/Containers/<bundle-id>/Data`. `getpwuid(getuid())->pw_dir` still
/// returns the real home. A container suffix is stripped when that is what the
/// system hands back. `WAYFINDER_TEST_HOME` overrides the result for tests.
public enum RealHomeDirectory {
    public static let environmentKey = "WAYFINDER_TEST_HOME"

    public static func resolve() -> URL {
        resolve(
            environment: ProcessInfo.processInfo.environment,
            passwordDirectory: PosixPasswordDirectory.current(),
            sandboxHomePath: FileManager.default.homeDirectoryForCurrentUser.path,
            userName: NSUserName()
        )
    }

    public static func resolve(
        environment: [String: String],
        passwordDirectory: String?,
        sandboxHomePath: String,
        userName: String
    ) -> URL {
        if let override = environment[environmentKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            let expanded = (override as NSString).expandingTildeInPath
            return url(for: expanded)
        }
        if let passwordDirectory, let chosen = homePath(from: passwordDirectory) {
            return url(for: chosen)
        }
        if let chosen = homePath(from: sandboxHomePath) {
            return url(for: chosen)
        }
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return url(for: "/Users/\(name.isEmpty ? "user" : name)")
    }

    /// Removes a trailing `/Library/Containers/<bundle-id>/Data` sandbox suffix.
    /// Other paths, including nested paths under that `Data` directory, are unchanged.
    public static func strippingSandboxContainer(_ path: String) -> String {
        let trimmed = trimTrailingSlash(path.trimmingCharacters(in: .whitespacesAndNewlines))
        let marker = "/Library/Containers/"
        guard let markerRange = trimmed.range(of: marker) else { return trimmed }
        let prefix = String(trimmed[..<markerRange.lowerBound])
        let rest = trimmed[markerRange.upperBound...]
        let parts = rest.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, parts[1] == "Data" else { return trimmed }
        guard prefix.count > 1, prefix.hasPrefix("/") else { return trimmed }
        return prefix
    }

    /// True when `path` is a sandbox container `Data` directory or something inside it.
    public static func isSandboxContainerHome(_ path: String) -> Bool {
        let trimmed = trimTrailingSlash(path.trimmingCharacters(in: .whitespacesAndNewlines))
        let marker = "/Library/Containers/"
        guard let markerRange = trimmed.range(of: marker) else { return false }
        let rest = trimmed[markerRange.upperBound...]
        let parts = rest.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return parts.count >= 2 && !parts[0].isEmpty && parts[1] == "Data"
    }

    static func homePath(from raw: String) -> String? {
        let stripped = strippingSandboxContainer(raw)
        guard !stripped.isEmpty, !isSandboxContainerHome(stripped) else { return nil }
        return stripped
    }

    private static func url(for path: String) -> URL {
        URL(fileURLWithPath: path, isDirectory: true).canonicalForNavigation
    }

    private static func trimTrailingSlash(_ path: String) -> String {
        var value = path
        while value.count > 1, value.hasSuffix("/") {
            value.removeLast()
        }
        return value
    }
}

enum PosixPasswordDirectory {
    /// `pw_dir` from `getpwuid(getuid())`. The string is copied immediately; the
    /// POSIX buffer is only valid until the next call.
    static func current() -> String? {
        guard let entry = getpwuid(getuid()) else { return nil }
        guard let directory = entry.pointee.pw_dir else { return nil }
        let path = String(cString: directory)
        return path.isEmpty ? nil : path
    }
}
