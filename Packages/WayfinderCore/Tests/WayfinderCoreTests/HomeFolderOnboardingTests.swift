import XCTest
import WayfinderCore

private final class FakeBookmarkCoder: BookmarkCoding {
    func bookmarkData(for url: URL) throws -> Data {
        Data(url.canonicalForNavigation.path.utf8)
    }

    func resolve(_ data: Data) throws -> ResolvedBookmark {
        let path = String(decoding: data, as: UTF8.self)
        return ResolvedBookmark(url: URL(fileURLWithPath: path), isStale: false)
    }

    func startAccessing(_ url: URL) -> Bool { true }

    func stopAccessing(_ url: URL) {}
}

final class HomeFolderOnboardingTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-onboarding-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testNeedsHomeGrantUntilHomeIsCovered() throws {
        let home = directory.appendingPathComponent("me", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let access = SandboxedFileAccess(
            persistence: InMemoryBookmarkPersistence(),
            coder: FakeBookmarkCoder(),
            alwaysAllowedRoots: []
        )

        XCTAssertTrue(HomeFolderOnboarding.needsHomeGrant(access: access, home: home))
        XCTAssertEqual(
            HomeFolderOnboarding.grantButtonTitle(for: home, home: home),
            "Grant access to your Home folder"
        )

        try access.grant(home)

        XCTAssertFalse(HomeFolderOnboarding.needsHomeGrant(access: access, home: home))
        XCTAssertEqual(access.accessStatus(for: home.appendingPathComponent("Documents")), .granted)
    }

    func testOpenPanelDirectoryUsesRealHomeAndNeverTheContainer() {
        let home = URL(fileURLWithPath: "/Users/ada", isDirectory: true)
        XCTAssertEqual(
            HomeFolderOnboarding.openPanelDirectory(forHome: home).path,
            "/Users/ada"
        )
        XCTAssertEqual(
            HomeFolderOnboarding.openPanelDirectory(pending: home, home: home).path,
            "/Users/ada"
        )

        let container = URL(
            fileURLWithPath: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            isDirectory: true
        )
        let panelHome = HomeFolderOnboarding.openPanelDirectory(forHome: container)
        XCTAssertFalse(RealHomeDirectory.isSandboxContainerHome(panelHome.path))
        XCTAssertFalse(panelHome.path.contains("/Library/Containers/"))

        let documents = home.appendingPathComponent("Documents", isDirectory: true)
        XCTAssertEqual(
            HomeFolderOnboarding.openPanelDirectory(pending: documents, home: home).path,
            documents.canonicalForNavigation.path
        )
        XCTAssertEqual(
            HomeFolderOnboarding.grantButtonTitle(for: documents, home: home),
            "Grant Folder Access…"
        )
    }
}
