import XCTest
import WayfinderCore

final class DirectoryLoaderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-loader-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: root.appendingPathComponent("Notes.txt"))
        try Data("secret".utf8).write(to: root.appendingPathComponent(".secret"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    func testLoadReadsMetadataWithoutWritingDSStore() throws {
        let before = try FileManager.default.contentsOfDirectory(atPath: root.path)
        let items = try DirectoryLoader.load(url: root, includingHidden: true)
        let after = try FileManager.default.contentsOfDirectory(atPath: root.path)

        XCTAssertEqual(Set(before), Set(after))
        XCTAssertFalse(after.contains(".DS_Store"))

        let names = Set(items.map(\.name))
        XCTAssertEqual(names, ["Documents", "Notes.txt", ".secret"])
        let documents = try XCTUnwrap(items.first { $0.name == "Documents" })
        XCTAssertTrue(documents.sortsAsFolder)
        XCTAssertNil(documents.size)
        XCTAssertEqual(documents.kind, "Folder")
        let notes = try XCTUnwrap(items.first { $0.name == "Notes.txt" })
        XCTAssertFalse(notes.isDirectory)
        XCTAssertEqual(notes.size, Int64("hello".utf8.count))
        XCTAssertNotNil(notes.modificationDate)
        let secret = try XCTUnwrap(items.first { $0.name == ".secret" })
        XCTAssertTrue(secret.isHidden)
    }

    func testHiddenFilesCanBeSkipped() throws {
        let items = try DirectoryLoader.load(url: root, includingHidden: false)
        XCTAssertFalse(items.contains { $0.name == ".secret" })
        XCTAssertTrue(items.contains { $0.name == "Notes.txt" })
    }

    func testChildFolderNames() throws {
        XCTAssertEqual(try DirectoryLoader.childFolderNames(in: root), ["Documents"])
    }

    func testDirectAccessDoesNotCreateDSStore() async throws {
        let access = DirectFileAccess()
        XCTAssertEqual(access.accessStatus(for: root), .granted)
        let items = try await access.contents(of: root, includingHidden: true)
        XCTAssertTrue(items.contains { $0.name == "Notes.txt" })
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertFalse(names.contains(".DS_Store"))
        XCTAssertEqual(access.restorePersistedAccess(), RestoreReport(restored: 0, failed: 0))
    }
}
