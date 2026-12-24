import Foundation

/// Volume facts used to name a folder independently of its current mount path.
public struct FolderVolumeInfo: Equatable, Sendable {
    public var volumeID: String
    public var volumeRootPath: String

    public init(volumeID: String, volumeRootPath: String) {
        self.volumeID = volumeID
        self.volumeRootPath = volumeRootPath
    }
}

/// Stable key for a folder's saved view.
///
/// External drives and shares often remount at a new path (`/Volumes/Disk 1`).
/// The volume UUID plus the path inside that volume stays the same, so the
/// override still applies. Settings stay in the app; nothing is written into
/// the folder.
public enum FolderViewIdentity {
    public static func key(for url: URL) -> String {
        let canonical = url.canonicalForNavigation
        return key(for: canonical, volume: liveVolume(for: canonical))
    }

    public static func key(for url: URL, volume: FolderVolumeInfo?) -> String {
        let path = url.canonicalForNavigation.path
        guard let volume else {
            return "path:\(path)"
        }
        let relative = relativePath(of: path, on: volume.volumeRootPath)
        return "\(volume.volumeID)|\(relative)"
    }

    /// Uses a cached volume identity when one is known, otherwise the path.
    /// Does not stat the volume, so a stalled share cannot freeze the caller.
    public static func cachedOrPathKey(for url: URL) -> String {
        key(for: url, volume: VolumeIdentityCache.shared.volume(for: url))
    }

    public static func liveVolume(for url: URL) -> FolderVolumeInfo? {
        let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeURLKey, .volumeIdentifierKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let volumeURL = values.volume else {
            return nil
        }
        let root = volumeURL.standardizedFileURL.path
        if let uuid = values.volumeUUIDString, !uuid.isEmpty {
            return FolderVolumeInfo(volumeID: "uuid:\(uuid)", volumeRootPath: root)
        }
        if !root.isEmpty {
            return FolderVolumeInfo(volumeID: "volume:\(root)", volumeRootPath: root)
        }
        if let identifier = values.volumeIdentifier {
            return FolderVolumeInfo(volumeID: "id:\(String(describing: identifier))", volumeRootPath: root)
        }
        return nil
    }

    /// Path of `folderPath` inside `volumeRootPath`. The volume root itself is `/`.
    public static func relativePath(of folderPath: String, on volumeRootPath: String) -> String {
        let folder = standardized(folderPath)
        let root = standardized(volumeRootPath)
        if folder == root { return "/" }
        if root == "/" {
            return folder.hasPrefix("/") ? folder : "/\(folder)"
        }
        let prefix = root.hasSuffix("/") ? root : root + "/"
        if folder.hasPrefix(prefix) {
            return "/" + String(folder.dropFirst(prefix.count))
        }
        return folder
    }

    private static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }
}

/// Volume identity remembered after a background listing. Main-thread view
/// settings read this instead of stating a possibly stalled mount.
public final class VolumeIdentityCache: @unchecked Sendable {
    public static let shared = VolumeIdentityCache()

    private let lock = NSLock()
    private var volumesByRoot: [String: FolderVolumeInfo] = [:]

    public init() {}

    public func remember(_ volume: FolderVolumeInfo, covering url: URL) {
        lock.lock()
        volumesByRoot[volume.volumeRootPath] = volume
        lock.unlock()
        _ = url
    }

    public func volume(for url: URL) -> FolderVolumeInfo? {
        let path = url.canonicalForNavigation.path
        lock.lock()
        let volumes = volumesByRoot
        lock.unlock()
        var best: FolderVolumeInfo?
        for volume in volumes.values {
            let root = volume.volumeRootPath
            if path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/") {
                if best == nil || root.count > best!.volumeRootPath.count {
                    best = volume
                }
            }
        }
        return best
    }

    public func removeVolumes(under rootPath: String) {
        lock.lock()
        volumesByRoot = volumesByRoot.filter { key, _ in
            key != rootPath && !key.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/")
        }
        lock.unlock()
    }
}
