import Foundation

/// One file or folder in a disk-usage tree.
///
/// `allocatedSize` is the space actually charged on disk. A directory's size
/// includes its own metadata plus every descendant, after hard links and APFS
/// clones have been counted once. `itemCount` is the number of filesystem
/// entries inside a directory (the directory itself is not included). A file
/// or symbolic link reports `1`.
public struct DiskUsageNode: Equatable, Sendable, Identifiable {
    public var id: String { url.canonicalForNavigation.path }
    public var url: URL
    public var name: String
    public var isDirectory: Bool
    public var isSymbolicLink: Bool
    public var isPackage: Bool
    public var allocatedSize: Int64
    public var itemCount: Int
    public var unreadable: Bool
    public var children: [DiskUsageNode]

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isSymbolicLink: Bool = false,
        isPackage: Bool = false,
        allocatedSize: Int64,
        itemCount: Int,
        unreadable: Bool = false,
        children: [DiskUsageNode] = []
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.isPackage = isPackage
        self.allocatedSize = allocatedSize
        self.itemCount = itemCount
        self.unreadable = unreadable
        self.children = children
    }

    public func descendant(named name: String) -> DiskUsageNode? {
        if self.name == name { return self }
        for child in children {
            if let found = child.descendant(named: name) { return found }
        }
        return nil
    }

    /// The node for `url` when this tree already contains it.
    public func node(at url: URL) -> DiskUsageNode? {
        if self.url.representsSameLocation(as: url) { return self }
        guard url.isDescendantOfLocation(self.url) else { return nil }
        for child in children {
            if let found = child.node(at: url) { return found }
        }
        return nil
    }
}

/// A point-in-time result from `DiskUsageScanner`, including a partial tree
/// while a scan is still running.
public struct DiskUsageSnapshot: Equatable, Sendable {
    public var root: DiskUsageNode
    public var scannedEntryCount: Int
    public var isComplete: Bool
    public var wasCancelled: Bool
    /// The walk stopped because the volume made no progress before the stall timeout.
    public var timedOut: Bool
    /// Directories that could not be listed (sandbox or POSIX permissions).
    public var unreadablePaths: [URL]
    public var errorCount: Int
    public var rootIsMissing: Bool

    public init(
        root: DiskUsageNode,
        scannedEntryCount: Int,
        isComplete: Bool,
        wasCancelled: Bool,
        unreadablePaths: [URL],
        errorCount: Int,
        rootIsMissing: Bool = false,
        timedOut: Bool = false
    ) {
        self.root = root
        self.scannedEntryCount = scannedEntryCount
        self.isComplete = isComplete
        self.wasCancelled = wasCancelled
        self.timedOut = timedOut
        self.unreadablePaths = unreadablePaths
        self.errorCount = errorCount
        self.rootIsMissing = rootIsMissing
    }

    public static func empty(root url: URL, missing: Bool = false) -> DiskUsageSnapshot {
        let node = DiskUsageNode(
            url: url,
            name: url.lastPathComponent,
            isDirectory: true,
            allocatedSize: 0,
            itemCount: 0,
            unreadable: missing
        )
        return DiskUsageSnapshot(
            root: node,
            scannedEntryCount: 0,
            isComplete: true,
            wasCancelled: false,
            unreadablePaths: missing ? [url] : [],
            errorCount: missing ? 1 : 0,
            rootIsMissing: missing
        )
    }

    /// A complete snapshot whose root is `node`, keeping only unreadable paths under it.
    public func rerooted(at node: DiskUsageNode) -> DiskUsageSnapshot {
        let paths = unreadablePaths.filter { path in
            path.representsSameLocation(as: node.url) || path.isDescendantOfLocation(node.url)
        }
        return DiskUsageSnapshot(
            root: node,
            scannedEntryCount: node.itemCount,
            isComplete: true,
            wasCancelled: false,
            unreadablePaths: paths,
            errorCount: paths.count,
            rootIsMissing: false
        )
    }
}
