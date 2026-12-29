import XCTest
import WayfinderCore

private final class TrackingBookmarkCoder: BookmarkCoding {
    private(set) var stopped: [URL] = []

    func bookmarkData(for url: URL) throws -> Data {
        Data(url.canonicalForNavigation.path.utf8)
    }

    func resolve(_ data: Data) throws -> ResolvedBookmark {
        let path = String(decoding: data, as: UTF8.self)
        return ResolvedBookmark(url: URL(fileURLWithPath: path), isStale: false)
    }

    func startAccessing(_ url: URL) -> Bool { true }

    func stopAccessing(_ url: URL) {
        stopped.append(url)
    }
}

final class FolderAccessListTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-grants-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testGrantedLocationsListsRootsAndRevokeRemovesCoverage() throws {
        let home = directory.appendingPathComponent("me", isDirectory: true)
        let documents = home.appendingPathComponent("Documents", isDirectory: true)
        let volumes = directory.appendingPathComponent("External", isDirectory: true)
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: volumes, withIntermediateDirectories: true)

        let store = InMemoryBookmarkPersistence()
        let coder = TrackingBookmarkCoder()
        let access = SandboxedFileAccess(
            persistence: store,
            coder: coder,
            alwaysAllowedRoots: []
        )

        XCTAssertTrue(access.grantedLocations().isEmpty)

        try access.grant(home)
        try access.grant(volumes)

        let listed = Set(access.grantedLocations().map(\.path))
        XCTAssertEqual(listed, [home.canonicalForNavigation.path, volumes.canonicalForNavigation.path])
        XCTAssertEqual(access.accessStatus(for: documents), .granted)

        access.revoke(home)

        XCTAssertEqual(access.grantedLocations().map(\.path), [volumes.canonicalForNavigation.path])
        XCTAssertEqual(access.accessStatus(for: home), .needsGrant)
        XCTAssertEqual(access.accessStatus(for: documents), .needsGrant)
        XCTAssertEqual(access.accessStatus(for: volumes), .granted)
        XCTAssertNil(store.data(forKey: home.canonicalForNavigation.path))
        XCTAssertFalse(coder.stopped.isEmpty)

        let reloaded = SandboxedFileAccess(persistence: store, coder: TrackingBookmarkCoder(), alwaysAllowedRoots: [])
        _ = reloaded.restorePersistedAccess()
        XCTAssertEqual(reloaded.accessStatus(for: home), .needsGrant)
        XCTAssertEqual(reloaded.accessStatus(for: volumes), .granted)
        XCTAssertEqual(reloaded.grantedLocations().map(\.path), [volumes.canonicalForNavigation.path])
    }

    func testRevokeIgnoresUnknownLocations() throws {
        let home = directory.appendingPathComponent("me", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let access = SandboxedFileAccess(
            persistence: InMemoryBookmarkPersistence(),
            coder: TrackingBookmarkCoder(),
            alwaysAllowedRoots: []
        )
        try access.grant(home)
        access.revoke(directory.appendingPathComponent("other", isDirectory: true))
        XCTAssertEqual(access.accessStatus(for: home), .granted)
        XCTAssertEqual(access.grantedLocations().count, 1)
    }
}
