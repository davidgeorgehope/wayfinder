import Foundation

/// Cooperative cancel flag for filesystem work.
///
/// A blocked `readdir` or `getattrlist` cannot be interrupted from user space.
/// Cancelling unblocks the waiter immediately; the worker thread is abandoned
/// until the kernel call returns, and its result is ignored.
public final class IOCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var handlers: [() -> Void] = []

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let pending = handlers
        handlers.removeAll()
        lock.unlock()
        for handler in pending {
            handler()
        }
    }

    public func onCancel(_ handler: @escaping () -> Void) {
        lock.lock()
        if cancelled {
            lock.unlock()
            handler()
            return
        }
        handlers.append(handler)
        lock.unlock()
    }

    public func throwIfCancelled() throws {
        if isCancelled {
            throw FileIOError.cancelled
        }
    }
}

public enum FileIOError: Error, Equatable, LocalizedError, Sendable {
    case cancelled
    case timedOut
    case unresponsive(URL)

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Loading was cancelled."
        case .timedOut, .unresponsive:
            return "This location is not responding."
        }
    }
}

/// Timeouts for remote shares, removable disks, and local folders.
public struct IOTimeoutPolicy: Equatable, Sendable {
    /// Stall timeout for `/Volumes/…` and other non-boot locations.
    public var externalTimeout: TimeInterval
    /// Longer cap for the boot volume so a large local folder can finish.
    public var localTimeout: TimeInterval

    public init(externalTimeout: TimeInterval = 3, localTimeout: TimeInterval = 12) {
        self.externalTimeout = externalTimeout
        self.localTimeout = localTimeout
    }

    public static let standard = IOTimeoutPolicy()

    /// `/Volumes/<name>` is treated as a share or removable disk without stating
    /// the path, so a stalled mount cannot freeze the timeout decision.
    public func timeout(for url: URL) -> TimeInterval {
        VolumePath.isExternal(url) ? externalTimeout : localTimeout
    }
}

/// Path helpers that do not touch the filesystem.
public enum VolumePath {
    public static func isolationKey(for url: URL) -> String {
        let path = url.standardizedFileURL.path
        if let root = externalRoot(forPath: path) {
            return root
        }
        return "/"
    }

    public static func isExternal(_ url: URL) -> Bool {
        externalRoot(forPath: url.standardizedFileURL.path) != nil
    }

    public static func externalRoot(forPath path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0] == "Volumes" else { return nil }
        return "/Volumes/\(parts[1])"
    }

    public static func isOnVolume(folder: URL, volumeRoot: URL) -> Bool {
        let folderPath = folder.standardizedFileURL.path
        let rootPath = volumeRoot.standardizedFileURL.path
        if folderPath == rootPath { return true }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return folderPath.hasPrefix(prefix)
    }
}
