import XCTest
import WayfinderCore

private final class FakeBookmarkCoder: BookmarkCoding {
    var stale = false
    var failResolve = false
    var resolvedOverride: URL?
    var started: [URL] = []
    private(set) var bookmarkCount = 0

    func bookmarkData(for url: URL) throws -> Data {
        bookmarkCount += 1
        return Data(url.canonicalForNavigation.path.utf8)
    }

    func resolve(_ data: Data) throws -> ResolvedBookmark {
        if failResolve { throw FileAccessError.bookmarkFailed("missing") }
        if let resolvedOverride {
            return ResolvedBookmark(url: resolvedOverride, isStale: stale)
        }
        let path = String(decoding: data, as: UTF8.self)
        return ResolvedBookmark(url: URL(fileURLWithPath: path), isStale: stale)
    }

    func startAccessing(_ url: URL) -> Bool {
        started.append(url)
        return true
    }

    func stopAccessing(_ url: URL) {}
}

final class FileAccessBookmarkTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-access-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testGrantCoversDescendantsButNotPrefixSiblings() async throws {
        let home = directory.appendingPathComponent("me", isDirectory: true)
        let documents = home.appendingPathComponent("Documents", isDirectory: true)
        let sibling = directory.appendingPathComponent("me2", isDirectory: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        try Data("hi".utf8).write(to: documents.appendingPathComponent("Notes.txt"))

        let coder = FakeBookmarkCoder()
        let access = SandboxedFileAccess(
            persistence: InMemoryBookmarkPersistence(),
            coder: coder,
            alwaysAllowedRoots: []
        )
        XCTAssertEqual(access.accessStatus(for: home), .needsGrant)
        do {
            _ = try await access.contents(of: documents, includingHidden: true)
            XCTFail("Expected needsGrant")
        } catch let error as FileAccessError {
            guard case .needsGrant = error else {
                XCTFail("Unexpected \(error)")
                return
            }
        }

        try access.grant(home)

        XCTAssertEqual(access.accessStatus(for: home), .granted)
        XCTAssertEqual(access.accessStatus(for: documents), .granted)
        XCTAssertEqual(access.accessStatus(for: sibling), .needsGrant)
        let items = try await access.contents(of: documents, includingHidden: true)
        XCTAssertTrue(items.contains { $0.name == "Notes.txt" })
        let listing = try FileManager.default.contentsOfDirectory(atPath: documents.path)
        XCTAssertFalse(listing.contains(".DS_Store"))
        XCTAssertFalse(coder.started.isEmpty)
    }

    func testRestoreRefreshesStaleBookmarksAndRepairsKeys() {
        let store = InMemoryBookmarkPersistence()
        let coder = FakeBookmarkCoder()
        let home = directory.appendingPathComponent("Home", isDirectory: true)
        let access = SandboxedFileAccess(persistence: store, coder: coder, alwaysAllowedRoots: [])
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        XCTAssertNoThrow(try access.grant(home))
        XCTAssertEqual(coder.bookmarkCount, 1)

        coder.stale = true
        let moved = directory.appendingPathComponent("Moved", isDirectory: true)
        coder.resolvedOverride = moved
        let reloaded = SandboxedFileAccess(persistence: store, coder: coder, alwaysAllowedRoots: [])
        let report = reloaded.restorePersistedAccess()

        XCTAssertEqual(report.restored, 1)
        XCTAssertEqual(report.failed, 0)
        XCTAssertEqual(coder.bookmarkCount, 2)
        XCTAssertEqual(access.accessStatus(for: home), .granted)
        XCTAssertEqual(reloaded.accessStatus(for: moved), .granted)
        XCTAssertNotNil(store.data(forKey: moved.canonicalForNavigation.path))
        XCTAssertNil(store.data(forKey: home.canonicalForNavigation.path))
    }

    func testBrokenBookmarkDoesNotCrashRestore() {
        let store = InMemoryBookmarkPersistence()
        let coder = FakeBookmarkCoder()
        let home = directory.appendingPathComponent("Home", isDirectory: true)
        let access = SandboxedFileAccess(persistence: store, coder: coder, alwaysAllowedRoots: [])
        XCTAssertNoThrow(try access.grant(home))

        coder.failResolve = true
        let reloaded = SandboxedFileAccess(persistence: store, coder: coder, alwaysAllowedRoots: [])
        let report = reloaded.restorePersistedAccess()

        XCTAssertEqual(report, RestoreReport(restored: 0, failed: 1))
        XCTAssertEqual(reloaded.accessStatus(for: home), .needsGrant)
    }

    func testAlwaysAllowedRootsSkipTheGrant() {
        let allowed = directory.appendingPathComponent("Container", isDirectory: true)
        let outside = directory.appendingPathComponent("Outside", isDirectory: true)
        let access = SandboxedFileAccess(
            persistence: InMemoryBookmarkPersistence(),
            coder: FakeBookmarkCoder(),
            alwaysAllowedRoots: [allowed]
        )
        XCTAssertEqual(access.accessStatus(for: allowed), .granted)
        XCTAssertEqual(access.accessStatus(for: allowed.appendingPathComponent("Logs")), .granted)
        XCTAssertEqual(access.accessStatus(for: outside), .needsGrant)
    }

    func testBookmarkFileRoundTripDoesNotTouchBrowsedFolder() throws {
        let browsed = directory.appendingPathComponent("Browsed", isDirectory: true)
        try FileManager.default.createDirectory(at: browsed, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("Support/bookmarks.plist")
        let persistence = FileBookmarkPersistence(fileURL: file)
        persistence.set(Data("bookmark".utf8), forKey: browsed.path)

        let reloaded = FileBookmarkPersistence(fileURL: file)
        XCTAssertEqual(reloaded.data(forKey: browsed.path), Data("bookmark".utf8))
        reloaded.set(nil, forKey: browsed.path)
        XCTAssertNil(FileBookmarkPersistence(fileURL: file).data(forKey: browsed.path))

        let names = try FileManager.default.contentsOfDirectory(atPath: browsed.path)
        XCTAssertFalse(names.contains(".DS_Store"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testSecurityScopedBookmarkRoundTripWhenSandboxAllows() throws {
        let coder = SecurityScopedBookmarkCoder()
        let url = FileManager.default.temporaryDirectory
        do {
            let data = try coder.bookmarkData(for: url)
            let resolved = try coder.resolve(data)
            XCTAssertTrue(resolved.url.representsSameLocation(as: url))
        } catch {
            throw XCTSkip("Security-scoped bookmarks require the app sandbox: \(error.localizedDescription)")
        }
    }
}
