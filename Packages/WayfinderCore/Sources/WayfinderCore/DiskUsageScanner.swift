import Darwin
import Foundation

public struct DiskUsageScanOptions: Equatable, Sendable {
    public var yieldEntryInterval: Int
    public var yieldTimeInterval: TimeInterval
    /// Use `getattrlistbulk` for directory walks. A malformed buffer falls back
    /// to URL resource values for the rest of that scan.
    public var useBulkEnumeration: Bool
    /// Seconds without progress before the scan is treated as unresponsive.
    /// `nil` uses `IOTimeoutPolicy` for the scan root. `0` disables the watchdog.
    public var stallTimeout: TimeInterval?
    /// When true, count `fileSize` / `ATTR_FILE_DATALENGTH` instead of allocated
    /// bytes. Used only by the Debug screenshot fixture, whose sparse files
    /// allocate almost nothing.
    public var useLogicalSize: Bool

    public init(
        yieldEntryInterval: Int = 64,
        yieldTimeInterval: TimeInterval = 0.08,
        useBulkEnumeration: Bool = true,
        stallTimeout: TimeInterval? = nil,
        useLogicalSize: Bool = false
    ) {
        self.yieldEntryInterval = max(1, yieldEntryInterval)
        self.yieldTimeInterval = yieldTimeInterval
        self.useBulkEnumeration = useBulkEnumeration
        self.stallTimeout = stallTimeout
        self.useLogicalSize = useLogicalSize
    }
}

/// Background, cancellable disk-usage walk.
///
/// Allocated sizes prefer `getattrlistbulk` (`ATTR_FILE_ALLOCSIZE`, plus
/// `ATTR_CMNEXT_PRIVATESIZE` / clone id when the volume provides them). The
/// resource-value fallback is `totalFileAllocatedSizeKey`, then
/// `fileAllocatedSizeKey`, then `fileSizeKey`. Hard links (`nlink > 1`) count
/// once per `(device, inode)`. APFS clone families count their shared bytes
/// once. Symbolic links contribute only the link itself and are never traversed.
public final class DiskUsageScanner: @unchecked Sendable {
    private let options: DiskUsageScanOptions
    /// Concurrent so a hung `getattrlistbulk` on one volume cannot pin later scans.
    private let queue = DispatchQueue(label: "app.wayfinder.disk-usage", qos: .userInitiated, attributes: .concurrent)
    private let watchdogQueue = DispatchQueue(label: "app.wayfinder.disk-usage.watchdog", qos: .userInitiated)
    private let stateLock = NSLock()
    private var activeFlag: CancelFlag?
    private var entryHook: ((Int) -> Void)?
    private var cache: [String: CacheEntry] = [:]
    private var generation: [String: Int] = [:]
    private let cacheLimit = 8

    /// Test hook invoked on the scan queue after each visited entry. Set it
    /// before starting a scan. It may block.
    var onEntryVisited: ((Int) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return entryHook
        }
        set {
            stateLock.lock()
            entryHook = newValue
            stateLock.unlock()
        }
    }

    public init(options: DiskUsageScanOptions = DiskUsageScanOptions()) {
        self.options = options
    }

    public func instantSnapshot(for url: URL) -> DiskUsageSnapshot? {
        let target = url.canonicalForNavigation
        stateLock.lock()
        let entries = cache
        stateLock.unlock()
        if let exact = entries[target.path], exact.snapshot.isComplete, !exact.snapshot.wasCancelled, !exact.snapshot.rootIsMissing {
            touch(target.path)
            return exact.snapshot
        }
        var best: (distance: Int, snapshot: DiskUsageSnapshot)?
        for (_, entry) in entries {
            let snapshot = entry.snapshot
            guard snapshot.isComplete, !snapshot.wasCancelled, !snapshot.rootIsMissing else { continue }
            guard let node = snapshot.root.node(at: target) else { continue }
            let distance = target.path.count - snapshot.root.url.canonicalForNavigation.path.count
            if best == nil || distance < best!.distance {
                best = (distance, snapshot.rerooted(at: node))
            }
        }
        return best?.snapshot
    }

    public func invalidate(_ url: URL) {
        let target = url.canonicalForNavigation
        stateLock.lock()
        defer { stateLock.unlock() }
        cache = cache.filter { _, entry in
            let root = entry.snapshot.root.url.canonicalForNavigation
            if root.representsSameLocation(as: target) { return false }
            if target.isDescendantOfLocation(root) { return false }
            if root.isDescendantOfLocation(target) { return false }
            return true
        }
        generation[target.path, default: 0] += 1
        let prefix = target.path == "/" ? "/" : target.path + "/"
        for key in Array(generation.keys) where key.hasPrefix(prefix) {
            generation[key, default: 0] += 1
        }
    }

    public func invalidateAll() {
        stateLock.lock()
        cache.removeAll()
        for key in generation.keys { generation[key, default: 0] += 1 }
        stateLock.unlock()
    }

    public func cancel() {
        stateLock.lock()
        activeFlag?.cancel()
        stateLock.unlock()
    }

    public func scan(root: URL) -> AsyncStream<DiskUsageSnapshot> {
        let flag = CancelFlag()
        let canonical = root.canonicalForNavigation
        stateLock.lock()
        activeFlag?.cancel()
        activeFlag = flag
        let hook = entryHook
        let generationAtStart = generation[canonical.path, default: 0]
        stateLock.unlock()

        return AsyncStream(bufferingPolicy: .bufferingNewest(8)) { continuation in
            let emitter = ScanEmitter(continuation: continuation)
            continuation.onTermination = { @Sendable _ in
                flag.cancel()
            }
            self.queue.async { [self] in
                self.run(
                    root: canonical,
                    flag: flag,
                    hook: hook,
                    generation: generationAtStart,
                    emitter: emitter
                )
            }
        }
    }

    public func completeScan(of root: URL) async -> DiskUsageSnapshot {
        var latest: DiskUsageSnapshot?
        for await snapshot in scan(root: root) {
            latest = snapshot
        }
        return latest ?? DiskUsageSnapshot.empty(root: root.canonicalForNavigation, missing: true)
    }

    private func run(
        root: URL,
        flag: CancelFlag,
        hook: ((Int) -> Void)?,
        generation generationAtStart: Int,
        emitter: ScanEmitter
    ) {
        let stall = resolvedStallTimeout(for: root)
        let progress = ScanProgress()
        let watchdog = startWatchdog(stall: stall, flag: flag, progress: progress, root: root, emitter: emitter)
        defer { watchdog?.cancel() }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            emitter.finish(DiskUsageSnapshot.empty(root: root, missing: true))
            return
        }
        if flag.isCancelled {
            emitter.finish(progress.terminalSnapshot(root: root, cancelled: true))
            return
        }
        let context = ScanContext(options: options, hook: hook, progress: progress)
        let node = MutableNode.directory(url: root)
        node.ownSize = metadataSize(of: root)
        emitter.yield(context.makeSnapshot(root: node, complete: false, cancelled: false))
        scan(directory: node, root: node, context: context, flag: flag, depth: 0, emitter: emitter)
        let timedOut = progress.didTimeOut
        let cancelled = flag.isCancelled || timedOut
        var snapshot = context.makeSnapshot(root: node, complete: !cancelled, cancelled: cancelled)
        snapshot.timedOut = timedOut
        if timedOut {
            snapshot.wasCancelled = true
            snapshot.isComplete = false
        }
        if !cancelled && !snapshot.rootIsMissing && currentGeneration(root) == generationAtStart {
            store(snapshot, for: root)
        }
        emitter.finish(snapshot)
    }

    private func scan(
        directory node: MutableNode,
        root: MutableNode,
        context: ScanContext,
        flag: CancelFlag,
        depth: Int,
        emitter: ScanEmitter
    ) {
        if flag.isCancelled { return }
        if depth > 256 {
            node.unreadable = true
            context.recordUnreadable(node.url)
            return
        }
        if let identity = directoryIdentity(node.url), !context.visitedDirectories.insert(identity).inserted {
            node.ownSize = 0
            return
        }
        let children: [ListedChild]
        do {
            children = try listChildren(of: node.url, context: context, flag: flag)
        } catch {
            if flag.isCancelled { return }
            node.unreadable = true
            context.recordUnreadable(node.url)
            return
        }
        for child in children {
            if flag.isCancelled { return }
            context.scannedEntryCount += 1
            context.noteProgress()
            context.hook?(context.scannedEntryCount)
            if flag.isCancelled { return }
            let measured = context.account(child)
            if child.isSymbolicLink || !child.isDirectory {
                let leaf = MutableNode.leaf(
                    url: child.url,
                    name: child.name,
                    symlink: child.isSymbolicLink,
                    size: measured
                )
                node.children.append(leaf)
            } else if child.deviceMismatch {
                let mount = MutableNode.directory(url: child.url)
                mount.name = child.name
                mount.ownSize = measured
                mount.recompute()
                node.children.append(mount)
            } else {
                let folder = MutableNode.directory(url: child.url)
                folder.name = child.name
                folder.isPackage = child.isPackage
                folder.ownSize = measured
                node.children.append(folder)
                scan(directory: folder, root: root, context: context, flag: flag, depth: depth + 1, emitter: emitter)
            }
            if context.shouldYield() {
                emitter.yield(context.makeSnapshot(root: root, complete: false, cancelled: false))
            }
        }
    }

    private func listChildren(of url: URL, context: ScanContext, flag: CancelFlag) throws -> [ListedChild] {
        if flag.isCancelled { throw FileIOError.cancelled }
        context.noteProgress()
        if context.bulkEnabled && options.useBulkEnumeration {
            do {
                let entries = try BulkDirectoryListing.list(url: url, isCancelled: { flag.isCancelled })
                if !context.bulkVerified {
                    if let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) {
                        if Set(names) != Set(entries.map(\.name)) {
                            context.bulkEnabled = false
                            return try resourceChildren(of: url)
                        }
                    }
                    context.bulkVerified = true
                }
                return entries.map { listedChild(from: $0, parent: url) }
            } catch let error as BulkDirectoryError {
                switch error {
                case .unsupported, .malformed:
                    context.bulkEnabled = false
                    return try resourceChildren(of: url)
                case .posix(let code):
                    if flag.isCancelled || code == EINTR { throw FileIOError.cancelled }
                    throw error
                }
            }
        }
        if flag.isCancelled { throw FileIOError.cancelled }
        return try resourceChildren(of: url)
    }

    private func listedChild(from entry: BulkDirectoryEntry, parent: URL) -> ListedChild {
        return ListedChild(
            name: entry.name,
            url: parent.appendingPathComponent(entry.name),
            isDirectory: entry.isDirectory,
            isSymbolicLink: entry.isSymbolicLink,
            isPackage: packageExtension(entry.name, isDirectory: entry.isDirectory),
            allocatedSize: options.useLogicalSize ? entry.logicalSize : entry.allocatedSize,
            privateSize: options.useLogicalSize ? nil : entry.privateSize,
            linkCount: entry.linkCount,
            device: entry.device,
            inode: entry.inode,
            cloneID: options.useLogicalSize ? nil : entry.cloneID,
            deviceMismatch: false
        )
    }

    private func resourceChildren(of url: URL) throws -> [ListedChild] {
        let keys: [URLResourceKey] = [
            .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .nameKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey,
            .linkCountKey, .fileResourceIdentifierKey
        ]
        let urls = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: []
        )
        var children: [ListedChild] = []
        children.reserveCapacity(urls.count)
        for item in urls {
            let values = try item.resourceValues(forKeys: Set(keys))
            let name = values.name ?? item.lastPathComponent
            let symlink = values.isSymbolicLink ?? false
            let directory = !symlink && (values.isDirectory ?? false)
            let posix = posixStat(item)
            let links = max(1, values.linkCount ?? posix?.links ?? 1)
            let size = measuredSize(values) ?? (posix.map { $0.blocks * 512 } ?? 0)
            children.append(ListedChild(
                name: name,
                url: item,
                isDirectory: directory,
                isSymbolicLink: symlink,
                isPackage: values.isPackage ?? false,
                allocatedSize: size,
                privateSize: nil,
                linkCount: symlink ? 1 : links,
                device: posix?.device ?? 0,
                inode: posix?.inode ?? 0,
                cloneID: nil,
                deviceMismatch: false
            ))
        }
        return children
    }

    private func metadataSize(of url: URL) -> Int64 {
        if let values = try? url.resourceValues(forKeys: [
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey, .isSymbolicLinkKey
        ]) {
            if values.isSymbolicLink == true {
                return posixStat(url).map { $0.blocks * 512 } ?? 0
            }
            if let size = measuredSize(values) { return size }
        }
        return posixStat(url).map { $0.blocks * 512 } ?? 0
    }

    private func measuredSize(_ values: URLResourceValues) -> Int64? {
        if options.useLogicalSize {
            if let size = values.fileSize { return Int64(max(0, size)) }
            return nil
        }
        return allocatedSize(values)
    }

    private func allocatedSize(_ values: URLResourceValues) -> Int64? {
        if let total = values.totalFileAllocatedSize { return Int64(max(0, total)) }
        if let allocated = values.fileAllocatedSize { return Int64(max(0, allocated)) }
        if let size = values.fileSize { return Int64(max(0, size)) }
        return nil
    }

    private func directoryIdentity(_ url: URL) -> FileIdentity? {
        guard let stat = posixStat(url), stat.inode != 0 else { return nil }
        return FileIdentity(device: stat.device, inode: stat.inode)
    }

    private func packageExtension(_ name: String, isDirectory: Bool) -> Bool {
        guard isDirectory else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return ["app", "bundle", "framework", "plugin", "kext", "photoslibrary"].contains(ext)
    }

    private func currentGeneration(_ url: URL) -> Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return generation[url.canonicalForNavigation.path, default: 0]
    }

    private func store(_ snapshot: DiskUsageSnapshot, for url: URL) {
        let key = url.canonicalForNavigation.path
        stateLock.lock()
        defer { stateLock.unlock() }
        cache[key] = CacheEntry(snapshot: snapshot, usedAt: CFAbsoluteTimeGetCurrent())
        if cache.count > cacheLimit {
            let overflow = cache.sorted { $0.value.usedAt < $1.value.usedAt }
            for entry in overflow.prefix(cache.count - cacheLimit) {
                cache.removeValue(forKey: entry.key)
            }
        }
    }

    private func touch(_ key: String) {
        stateLock.lock()
        cache[key]?.usedAt = CFAbsoluteTimeGetCurrent()
        stateLock.unlock()
    }

    private func resolvedStallTimeout(for root: URL) -> TimeInterval {
        if let stallTimeout = options.stallTimeout {
            return stallTimeout
        }
        return IOTimeoutPolicy.standard.timeout(for: root)
    }

    private func startWatchdog(
        stall: TimeInterval,
        flag: CancelFlag,
        progress: ScanProgress,
        root: URL,
        emitter: ScanEmitter
    ) -> DispatchSourceTimer? {
        guard stall > 0 else { return nil }
        let timer = DispatchSource.makeTimerSource(queue: watchdogQueue)
        timer.schedule(deadline: .now() + min(0.25, stall), repeating: min(0.25, max(stall / 4, 0.05)))
        timer.setEventHandler {
            guard progress.stalled(for: stall) else { return }
            progress.markTimedOut()
            flag.cancel()
            var snapshot = DiskUsageSnapshot.empty(root: root, missing: false)
            snapshot.isComplete = false
            snapshot.wasCancelled = true
            snapshot.timedOut = true
            snapshot.scannedEntryCount = progress.entryCount
            emitter.finish(snapshot)
        }
        timer.resume()
        return timer
    }
}

private struct CacheEntry {
    var snapshot: DiskUsageSnapshot
    var usedAt: CFAbsoluteTime
}

private struct FileIdentity: Hashable {
    var device: UInt64
    var inode: UInt64
}

private struct CloneIdentity: Hashable {
    var device: UInt64
    var cloneID: UInt64
}

private struct ListedChild {
    var name: String
    var url: URL
    var isDirectory: Bool
    var isSymbolicLink: Bool
    var isPackage: Bool
    var allocatedSize: Int64
    var privateSize: Int64?
    var linkCount: Int
    var device: UInt64
    var inode: UInt64
    var cloneID: UInt64?
    var deviceMismatch: Bool
}

private struct POSIXAttributes {
    var device: UInt64
    var inode: UInt64
    var links: Int
    var blocks: Int64
}

private func posixStat(_ url: URL) -> POSIXAttributes? {
    var info = Darwin.stat()
    let result: Int32 = url.withUnsafeFileSystemRepresentation { pointer in
        guard let pointer else { return -1 }
        return lstat(pointer, &info)
    }
    guard result == 0 else { return nil }
    return POSIXAttributes(
        device: UInt64(bitPattern: Int64(info.st_dev)),
        inode: UInt64(info.st_ino),
        links: Int(info.st_nlink),
        blocks: Int64(info.st_blocks)
    )
}

private final class ScanEmitter: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<DiskUsageSnapshot>.Continuation?
    private var finished = false

    init(continuation: AsyncStream<DiskUsageSnapshot>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ snapshot: DiskUsageSnapshot) {
        lock.lock()
        let current = finished ? nil : continuation
        lock.unlock()
        current?.yield(snapshot)
    }

    func finish(_ snapshot: DiskUsageSnapshot) {
        lock.lock()
        guard !finished, let continuation else {
            lock.unlock()
            return
        }
        finished = true
        self.continuation = nil
        lock.unlock()
        continuation.yield(snapshot)
        continuation.finish()
    }
}

private final class ScanProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var lastProgress = CFAbsoluteTimeGetCurrent()
    private var timedOut = false
    private var storedEntryCount = 0

    var entryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedEntryCount
    }

    var didTimeOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return timedOut
    }

    func note(entryCount: Int) {
        lock.lock()
        storedEntryCount = entryCount
        lastProgress = CFAbsoluteTimeGetCurrent()
        lock.unlock()
    }

    func beat() {
        lock.lock()
        lastProgress = CFAbsoluteTimeGetCurrent()
        lock.unlock()
    }

    func stalled(for timeout: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if timedOut { return false }
        return CFAbsoluteTimeGetCurrent() - lastProgress >= timeout
    }

    func markTimedOut() {
        lock.lock()
        timedOut = true
        lock.unlock()
    }

    func terminalSnapshot(root: URL, cancelled: Bool) -> DiskUsageSnapshot {
        var snapshot = DiskUsageSnapshot.empty(root: root, missing: false)
        snapshot.isComplete = false
        snapshot.wasCancelled = cancelled
        snapshot.timedOut = didTimeOut
        snapshot.scannedEntryCount = entryCount
        return snapshot
    }
}

private final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
    func cancel() {
        lock.lock()
        flag = true
        lock.unlock()
    }
}

private final class MutableNode {
    var url: URL
    var name: String
    var isDirectory: Bool
    var isSymbolicLink: Bool
    var isPackage: Bool
    var ownSize: Int64
    var allocatedSize: Int64
    var itemCount: Int
    var unreadable: Bool
    var children: [MutableNode] = []

    init(url: URL, name: String, isDirectory: Bool, isSymbolicLink: Bool) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isSymbolicLink = isSymbolicLink
        self.isPackage = false
        self.ownSize = 0
        self.allocatedSize = 0
        self.itemCount = isDirectory && !isSymbolicLink ? 0 : 1
        self.unreadable = false
    }

    static func directory(url: URL) -> MutableNode {
        let name = url.lastPathComponent
        return MutableNode(
            url: url,
            name: name.isEmpty ? url.path : name,
            isDirectory: true,
            isSymbolicLink: false
        )
    }

    static func leaf(url: URL, name: String, symlink: Bool, size: Int64) -> MutableNode {
        let node = MutableNode(url: url, name: name, isDirectory: false, isSymbolicLink: symlink)
        node.ownSize = size
        node.allocatedSize = size
        node.itemCount = 1
        return node
    }

    func recompute() {
        if isDirectory && !isSymbolicLink {
            var sum = max(0, ownSize)
            var count = 0
            for child in children {
                child.recompute()
                sum += max(0, child.allocatedSize)
                if child.isDirectory && !child.isSymbolicLink {
                    count += child.itemCount + 1
                } else {
                    count += child.itemCount
                }
            }
            allocatedSize = sum
            itemCount = count
        } else {
            allocatedSize = max(0, ownSize)
            itemCount = 1
        }
    }

    func freeze() -> DiskUsageNode {
        let frozen = children.map { $0.freeze() }.sorted { lhs, rhs in
            if lhs.allocatedSize != rhs.allocatedSize { return lhs.allocatedSize > rhs.allocatedSize }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return DiskUsageNode(
            url: url,
            name: name,
            isDirectory: isDirectory,
            isSymbolicLink: isSymbolicLink,
            isPackage: isPackage,
            allocatedSize: allocatedSize,
            itemCount: itemCount,
            unreadable: unreadable,
            children: frozen
        )
    }
}

private final class ScanContext {
    let options: DiskUsageScanOptions
    let hook: ((Int) -> Void)?
    let progress: ScanProgress
    var scannedEntryCount = 0
    var bulkEnabled: Bool
    var bulkVerified = false
    var unreadable: [URL] = []
    var errorCount = 0
    var seenInodes: Set<FileIdentity> = []
    var seenClones: Set<CloneIdentity> = []
    var visitedDirectories: Set<FileIdentity> = []
    private var lastYield = CFAbsoluteTimeGetCurrent()
    private var entriesAtYield = 0

    init(options: DiskUsageScanOptions, hook: ((Int) -> Void)?, progress: ScanProgress) {
        self.options = options
        self.hook = hook
        self.progress = progress
        self.bulkEnabled = options.useBulkEnumeration
    }

    func noteProgress() {
        progress.note(entryCount: scannedEntryCount)
    }

    func recordUnreadable(_ url: URL) {
        errorCount += 1
        if !unreadable.contains(where: { $0.representsSameLocation(as: url) }) {
            unreadable.append(url)
        }
    }

    /// Charges `child` once across hard links and APFS clone families.
    func account(_ child: ListedChild) -> Int64 {
        let allocated = max(0, child.allocatedSize)
        if child.isSymbolicLink || child.isDirectory {
            return allocated
        }
        if child.linkCount > 1, child.inode != 0 {
            let identity = FileIdentity(device: child.device, inode: child.inode)
            if seenInodes.contains(identity) { return 0 }
            seenInodes.insert(identity)
        }
        if let cloneID = child.cloneID, cloneID != 0 {
            let group = CloneIdentity(device: child.device, cloneID: cloneID)
            if seenClones.contains(group) {
                return child.privateSize ?? 0
            }
            seenClones.insert(group)
        }
        return allocated
    }

    func shouldYield() -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        let dueByCount = scannedEntryCount - entriesAtYield >= options.yieldEntryInterval
        let dueByTime = options.yieldTimeInterval <= 0 || now - lastYield >= options.yieldTimeInterval
        guard dueByCount && dueByTime else { return false }
        lastYield = now
        entriesAtYield = scannedEntryCount
        return true
    }

    func makeSnapshot(root: MutableNode, complete: Bool, cancelled: Bool) -> DiskUsageSnapshot {
        root.recompute()
        return DiskUsageSnapshot(
            root: root.freeze(),
            scannedEntryCount: scannedEntryCount,
            isComplete: complete,
            wasCancelled: cancelled,
            unreadablePaths: unreadable.sorted { $0.path < $1.path },
            errorCount: errorCount,
            rootIsMissing: false
        )
    }
}
