import Foundation

/// App-scoped security-scoped bookmarks for the Mac App Store build.
///
/// A folder is readable when a stored bookmark covers it, or when it sits in
/// `alwaysAllowedRoots` (the app container). Everything else reports
/// `needsGrant` so the app can show Grant Folder Access.
public final class SandboxedFileAccess: FileAccess {
    private let persistence: BookmarkPersistence
    private let coder: BookmarkCoding
    private let alwaysAllowedRoots: [URL]
    private let listing: ResponsiveDirectoryListing
    private var activeRoots: [URL] = []
    private let lock = NSLock()

    public init(
        persistence: BookmarkPersistence,
        coder: BookmarkCoding,
        alwaysAllowedRoots: [URL] = [],
        listing: ResponsiveDirectoryListing = ResponsiveDirectoryListing()
    ) {
        self.persistence = persistence
        self.coder = coder
        self.alwaysAllowedRoots = alwaysAllowedRoots.map(\.canonicalForNavigation)
        self.listing = listing
    }

    public func contents(
        of url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) async throws -> [DirectoryItem] {
        guard accessStatus(for: url) == .granted else {
            throw FileAccessError.needsGrant(url)
        }
        do {
            return try await listing.load(url: url, includingHidden: includingHidden, cancellation: cancellation)
        } catch {
            throw DirectFileAccess.map(error, url: url)
        }
    }

    public func childFolderNames(in url: URL) throws -> [String] {
        guard accessStatus(for: url) == .granted else {
            throw FileAccessError.needsGrant(url)
        }
        do {
            return try DirectoryLoader.childFolderNames(in: url)
        } catch {
            throw DirectFileAccess.map(error, url: url)
        }
    }

    public func folderExists(at url: URL) async -> Bool {
        await listing.folderExists(at: url)
    }

    public func accessStatus(for url: URL) -> AccessStatus {
        if isAllowed(url) { return .granted }
        return .needsGrant
    }

    public func grant(_ url: URL) throws {
        let canonical = url.canonicalForNavigation
        let data: Data
        do {
            data = try coder.bookmarkData(for: canonical)
        } catch {
            throw FileAccessError.bookmarkFailed(error.localizedDescription)
        }
        let key = canonical.path
        persistence.set(data, forKey: key)
        // The open panel has already scoped this URL for the session. Remember it
        // even if a second startAccessing call reports false.
        _ = coder.startAccessing(canonical)
        remember(canonical)
    }

    public func grantedLocations() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return activeRoots.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    public func revoke(_ url: URL) {
        let canonical = url.canonicalForNavigation
        lock.lock()
        let match = activeRoots.first { $0.representsSameLocation(as: canonical) }
        if let match {
            activeRoots.removeAll { $0.representsSameLocation(as: match) }
        }
        lock.unlock()
        guard let match else { return }
        coder.stopAccessing(match)
        persistence.set(nil, forKey: match.path)
        persistence.set(nil, forKey: canonical.path)
        for key in persistence.allKeys() {
            let keyURL = URL(fileURLWithPath: key, isDirectory: true)
            if keyURL.representsSameLocation(as: match) {
                persistence.set(nil, forKey: key)
            }
        }
    }

    @discardableResult
    public func restorePersistedAccess() -> RestoreReport {
        var restored = 0
        var failed = 0
        for key in persistence.allKeys() {
            guard let data = persistence.data(forKey: key) else { continue }
            do {
                let resolved = try coder.resolve(data)
                let canonical = resolved.url.canonicalForNavigation
                guard coder.startAccessing(canonical) else {
                    failed += 1
                    continue
                }
                var bookmark = data
                if resolved.isStale {
                    if let refreshed = try? coder.bookmarkData(for: canonical) {
                        bookmark = refreshed
                    }
                }
                if key != canonical.path {
                    persistence.set(nil, forKey: key)
                }
                persistence.set(bookmark, forKey: canonical.path)
                remember(canonical)
                restored += 1
            } catch {
                failed += 1
            }
        }
        return RestoreReport(restored: restored, failed: failed)
    }

    private func remember(_ url: URL) {
        lock.lock()
        defer { lock.unlock() }
        if !activeRoots.contains(where: { $0.representsSameLocation(as: url) }) {
            activeRoots.append(url)
        }
    }

    private func isAllowed(_ url: URL) -> Bool {
        lock.lock()
        let roots = activeRoots
        lock.unlock()
        if roots.contains(where: { PathCoverage.covers(root: $0, candidate: url) }) {
            return true
        }
        return alwaysAllowedRoots.contains { PathCoverage.covers(root: $0, candidate: url) }
    }
}
