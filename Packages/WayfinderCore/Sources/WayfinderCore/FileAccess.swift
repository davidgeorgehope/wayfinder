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

    public var errorDescription: String? {
        switch self {
        case .needsGrant:
            return "Wayfinder needs permission to open this folder."
        case .unreadable:
            return "This folder can't be read."
        case .bookmarkFailed(let detail):
            return "Couldn't save folder access. \(detail)"
        }
    }
}

public protocol FileAccess: AnyObject {
    func contents(of url: URL, includingHidden: Bool) async throws -> [DirectoryItem]
    func childFolderNames(in url: URL) throws -> [String]
    func accessStatus(for url: URL) -> AccessStatus
    func grant(_ url: URL) throws
    @discardableResult
    func restorePersistedAccess() -> RestoreReport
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
    public init() {}

    public func contents(of url: URL, includingHidden: Bool) async throws -> [DirectoryItem] {
        let target = url
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let items = try DirectoryLoader.load(url: target, includingHidden: includingHidden)
                    continuation.resume(returning: items)
                } catch {
                    continuation.resume(throwing: Self.map(error, url: target))
                }
            }
        }
    }

    public func childFolderNames(in url: URL) throws -> [String] {
        do {
            return try DirectoryLoader.childFolderNames(in: url)
        } catch {
            throw Self.map(error, url: url)
        }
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
        return FileAccessError.unreadable(url)
    }
}
