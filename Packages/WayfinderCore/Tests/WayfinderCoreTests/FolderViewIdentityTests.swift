import XCTest
import WayfinderCore

final class FolderViewIdentityTests: XCTestCase {
    func testSameVolumeRelativePathSurvivesANewMountPoint() {
        let first = FolderViewIdentity.key(
            for: URL(fileURLWithPath: "/Volumes/Archive/Photos/2024"),
            volume: FolderVolumeInfo(volumeID: "uuid:ARCHIVE", volumeRootPath: "/Volumes/Archive")
        )
        let remount = FolderViewIdentity.key(
            for: URL(fileURLWithPath: "/Volumes/Archive 1/Photos/2024"),
            volume: FolderVolumeInfo(volumeID: "uuid:ARCHIVE", volumeRootPath: "/Volumes/Archive 1")
        )
        XCTAssertEqual(first, remount)
        XCTAssertEqual(first, "uuid:ARCHIVE|/Photos/2024")
    }

    func testDifferentFoldersOnTheSameVolumeStayDistinct() {
        let volume = FolderVolumeInfo(volumeID: "uuid:ARCHIVE", volumeRootPath: "/Volumes/Archive")
        let photos = FolderViewIdentity.key(for: URL(fileURLWithPath: "/Volumes/Archive/Photos"), volume: volume)
        let movies = FolderViewIdentity.key(for: URL(fileURLWithPath: "/Volumes/Archive/Movies"), volume: volume)
        XCTAssertNotEqual(photos, movies)
    }

    func testVolumeRootIsSlash() {
        let key = FolderViewIdentity.key(
            for: URL(fileURLWithPath: "/Volumes/Archive"),
            volume: FolderVolumeInfo(volumeID: "uuid:ARCHIVE", volumeRootPath: "/Volumes/Archive")
        )
        XCTAssertEqual(key, "uuid:ARCHIVE|/")
    }

    func testMissingVolumeFallsBackToThePath() {
        let key = FolderViewIdentity.key(
            for: URL(fileURLWithPath: "/Users/me/Documents"),
            volume: nil
        )
        XCTAssertEqual(key, "path:/Users/me/Documents")
    }

    func testLiveKeyIsStableAndDoesNotWriteIntoTheFolder() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("wayfinder-identity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let first = FolderViewIdentity.key(for: folder)
        let second = FolderViewIdentity.key(for: folder)
        XCTAssertEqual(first, second)
        XCTAssertFalse(first.isEmpty)

        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertFalse(names.contains(".DS_Store"))
        XCTAssertTrue(names.isEmpty)
    }
}
