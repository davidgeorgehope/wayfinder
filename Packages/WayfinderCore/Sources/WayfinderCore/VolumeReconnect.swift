import Foundation

/// Last folder a window was showing on a volume that went away.
public struct RememberedVolumeLocation: Equatable, Sendable {
    public var volumeRootPath: String
    public var folderPath: String
    public var relativePath: String

    public init(volumeRootPath: String, folderPath: String, relativePath: String) {
        self.volumeRootPath = volumeRootPath
        self.folderPath = folderPath
        self.relativePath = relativePath
    }

    public static func capture(folder: URL) -> RememberedVolumeLocation? {
        let folderPath = folder.standardizedFileURL.path
        guard let root = VolumePath.externalRoot(forPath: folderPath) else { return nil }
        let relative = FolderViewIdentity.relativePath(of: folderPath, on: root)
        return RememberedVolumeLocation(
            volumeRootPath: root,
            folderPath: folderPath,
            relativePath: relative
        )
    }
}

/// Rebuilds a folder URL after a share or disk remounts, including at a new path.
public enum VolumeReconnect {
    public static func restoredFolder(
        remembered: RememberedVolumeLocation,
        remountedRoot: URL
    ) -> URL {
        let root = remountedRoot.standardizedFileURL
        if remembered.relativePath == "/" {
            return root
        }
        let trimmed = remembered.relativePath.hasPrefix("/")
            ? String(remembered.relativePath.dropFirst())
            : remembered.relativePath
        if trimmed.isEmpty {
            return root
        }
        return root.appendingPathComponent(trimmed).standardizedFileURL
    }

    public static func matches(remembered: RememberedVolumeLocation, mountedRoot: URL) -> Bool {
        let mounted = mountedRoot.standardizedFileURL.path
        if mounted == remembered.volumeRootPath { return true }
        // `/Volumes/Share 1` after `/Volumes/Share` went away: same leaf name prefix.
        let rememberedName = URL(fileURLWithPath: remembered.volumeRootPath).lastPathComponent
        let mountedName = mountedRoot.lastPathComponent
        if mountedName == rememberedName { return true }
        if mountedName.hasPrefix(rememberedName + " ") { return true }
        return false
    }
}

/// Snapshot of a mounted volume. Built off the main thread.
public struct MountedVolumeInfo: Equatable, Sendable {
    public var url: URL
    public var name: String

    public init(url: URL, name: String) {
        self.url = url
        self.name = name
    }
}

public enum VolumeCatalog {
    /// Lists mounted volumes. Call from a background queue; `mountedVolumeURLs`
    /// can stall when a share is wedged.
    public static func mountedVolumes() -> [MountedVolumeInfo] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey],
            options: [.skipHiddenVolumes]
        ) ?? []
        return urls.compactMap { url in
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
            guard !name.isEmpty else { return nil }
            return MountedVolumeInfo(url: url, name: name)
        }
    }

    public static func isLocalVolume(at url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? true
    }
}
