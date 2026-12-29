import Foundation

public enum AccessStatus: Equatable, Sendable {
    case granted
    case needsGrant
}

public struct RestoreReport: Equatable, Sendable {
    public var restored: Int
    public var failed: Int

    public init(restored: Int, failed: Int) {
        self.restored = restored
        self.failed = failed
    }
}

public enum FileAccessError: Error, Equatable, LocalizedError {
    case needsGrant(URL)
    case unreadable(URL)
    case bookmarkFailed(String)
    case unresponsive(URL)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .needsGrant:
            return "Wayfinder needs permission to open this folder."
        case .unreadable:
            return "This folder can't be read."
        case .bookmarkFailed(let detail):
            return "Couldn't save folder access. \(detail)"
        case .unresponsive:
            return "This location is not responding."
        case .cancelled:
            return "Loading was cancelled."
        }
    }
}

public protocol FileAccess: AnyObject {
    func contents(of url: URL, includingHidden: Bool) async throws -> [DirectoryItem]
    func contents(of url: URL, includingHidden: Bool, cancellation: IOCancellation) async throws -> [DirectoryItem]
    func childFolderNames(in url: URL) throws -> [String]
    func childFolderNames(in url: URL, cancellation: IOCancellation) async throws -> [String]
    func folderExists(at url: URL) async -> Bool
    func accessStatus(for url: URL) -> AccessStatus
    func grant(_ url: URL) throws
    /// Folders the user has granted, excluding always-readable roots such as the app container.
    func grantedLocations() -> [URL]
    /// Drops a persisted grant. No-op when `url` is not one of `grantedLocations()`.
    func revoke(_ url: URL)
    @discardableResult
    func restorePersistedAccess() -> RestoreReport
}

extension FileAccess {
    public func grantedLocations() -> [URL] { [] }

    public func revoke(_ url: URL) {}

    public func contents(of url: URL, includingHidden: Bool) async throws -> [DirectoryItem] {
        try await contents(of: url, includingHidden: includingHidden, cancellation: IOCancellation())
    }

    public func childFolderNames(in url: URL, cancellation: IOCancellation) async throws -> [String] {
        try await contents(of: url, includingHidden: false, cancellation: cancellation)
            .filter(\.sortsAsFolder)
            .map(\.name)
    }

    public func folderExists(at url: URL) async -> Bool {
        await ResponsiveDirectoryListing().folderExists(at: url)
    }
}

public struct ResolvedBookmark: Equatable, Sendable {
    public var url: URL
    public var isStale: Bool

    public init(url: URL, isStale: Bool) {
        self.url = url
        self.isStale = isStale
    }
}

public protocol BookmarkCoding: AnyObject {
    func bookmarkData(for url: URL) throws -> Data
    func resolve(_ data: Data) throws -> ResolvedBookmark
    func startAccessing(_ url: URL) -> Bool
    func stopAccessing(_ url: URL)
}

/// Reads whatever the process can already see. Used by unit tests and the
/// UI-test fixture. The shipping app uses `SandboxedFileAccess` instead.
public final class DirectFileAccess: FileAccess {
    private let listing: ResponsiveDirectoryListing

    public init(
        listing: ResponsiveDirectoryListing = ResponsiveDirectoryListing()
    ) {
        self.listing = listing
    }

    public func contents(
        of url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) async throws -> [DirectoryItem] {
        do {
            return try await listing.load(url: url, includingHidden: includingHidden, cancellation: cancellation)
        } catch {
            throw Self.map(error, url: url)
        }
    }

    public func childFolderNames(in url: URL) throws -> [String] {
        do {
            return try DirectoryLoader.childFolderNames(in: url)
        } catch {
            throw Self.map(error, url: url)
        }
    }

    public func folderExists(at url: URL) async -> Bool {
        await listing.folderExists(at: url)
    }

    public func accessStatus(for url: URL) -> AccessStatus {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .needsGrant
        }
        return FileManager.default.isReadableFile(atPath: url.path) ? .granted : .needsGrant
    }

    public func grant(_ url: URL) throws {
        _ = url.startAccessingSecurityScopedResource()
    }

    public func restorePersistedAccess() -> RestoreReport {
        RestoreReport(restored: 0, failed: 0)
    }

    static func map(_ error: Error, url: URL) -> Error {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError {
            return FileAccessError.needsGrant(url)
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EACCES) {
            return FileAccessError.needsGrant(url)
        }
        if let access = error as? FileAccessError { return access }
        if let io = error as? FileIOError {
            switch io {
            case .cancelled:
                return FileAccessError.cancelled
            case .timedOut, .unresponsive:
                return FileAccessError.unresponsive(url)
            }
        }
        return FileAccessError.unreadable(url)
    }
}
