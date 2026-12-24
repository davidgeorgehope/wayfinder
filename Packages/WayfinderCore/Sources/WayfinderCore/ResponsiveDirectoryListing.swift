import Foundation

/// One directory read. Tests inject a slow or failing reader.
public protocol DirectoryReading: Sendable {
    func readDirectory(
        at url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) throws -> [DirectoryItem]
}

public struct LiveDirectoryReader: DirectoryReading {
    public init() {}

    public func readDirectory(
        at url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) throws -> [DirectoryItem] {
        try DirectoryLoader.load(url: url, includingHidden: includingHidden, cancellation: cancellation)
    }
}

/// Directory listing that stays off the caller thread, honours cancel, and
/// times out when a share or removable disk stops answering.
public final class ResponsiveDirectoryListing: @unchecked Sendable {
    private let reader: DirectoryReading
    private let executor: FileIOExecutor
    private let policy: IOTimeoutPolicy

    public init(
        reader: DirectoryReading = LiveDirectoryReader(),
        executor: FileIOExecutor = .shared,
        policy: IOTimeoutPolicy = .standard
    ) {
        self.reader = reader
        self.executor = executor
        self.policy = policy
    }

    public func load(
        url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> [DirectoryItem] {
        let reader = self.reader
        return try await executor.perform(
            at: url,
            policy: policy,
            cancellation: cancellation
        ) {
            let items = try reader.readDirectory(at: url, includingHidden: includingHidden, cancellation: cancellation)
            if let volume = FolderViewIdentity.liveVolume(for: url) {
                VolumeIdentityCache.shared.remember(volume, covering: url)
            }
            return items
        }
    }

    public func childFolderNames(
        in url: URL,
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> [String] {
        try await load(url: url, includingHidden: false, cancellation: cancellation)
            .filter(\.sortsAsFolder)
            .map(\.name)
    }

    public func folderExists(
        at url: URL,
        cancellation: IOCancellation = IOCancellation()
    ) async -> Bool {
        let target = url
        do {
            return try await executor.perform(at: url, policy: policy, cancellation: cancellation) {
                var isDirectory: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory)
                return exists && isDirectory.boolValue
            }
        } catch {
            return false
        }
    }
}
