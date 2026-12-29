import XCTest
import WayfinderCore

final class PathSubmissionTests: XCTestCase {
    private let downloads = URL(fileURLWithPath: "/Users/me/Downloads")
    private let notes = URL(fileURLWithPath: "/Users/me/Documents/Notes.txt")

    func testGrantedFolderOpens() {
        XCTAssertEqual(
            PathSubmission.outcome(resolved: downloads, access: .granted, folderExists: true, fileExists: true),
            .openFolder(downloads.canonicalForNavigation)
        )
    }

    func testUngrantedFolderAsksForGrantEvenWhenExistenceIsHidden() {
        XCTAssertEqual(
            PathSubmission.outcome(resolved: downloads, access: .needsGrant, folderExists: false, fileExists: false),
            .requestGrant(downloads.canonicalForNavigation)
        )
        XCTAssertEqual(
            PathSubmission.outcome(resolved: downloads, access: .needsGrant, folderExists: true, fileExists: true),
            .requestGrant(downloads.canonicalForNavigation)
        )
    }

    func testUngrantedFileAsksToGrantTheParentFolder() {
        XCTAssertEqual(
            PathSubmission.outcome(resolved: notes, access: .needsGrant, folderExists: false, fileExists: true),
            .requestGrant(URL(fileURLWithPath: "/Users/me/Documents").canonicalForNavigation)
        )
    }

    func testGrantedFileOpensAndMissingPathDoesNothing() {
        XCTAssertEqual(
            PathSubmission.outcome(resolved: notes, access: .granted, folderExists: false, fileExists: true),
            .openFile(notes.canonicalForNavigation)
        )
        XCTAssertEqual(
            PathSubmission.outcome(resolved: downloads, access: .granted, folderExists: false, fileExists: false),
            .missing
        )
    }

    func testExternalVolumeOpensEvenIfTheStatHasNotReturned() {
        let share = URL(fileURLWithPath: "/Volumes/Share/Projects")
        XCTAssertEqual(
            PathSubmission.outcome(resolved: share, access: .granted, folderExists: false, fileExists: false),
            .openFolder(share.canonicalForNavigation)
        )
        XCTAssertEqual(
            PathSubmission.outcome(resolved: share, access: .needsGrant, folderExists: false, fileExists: false),
            .requestGrant(share.canonicalForNavigation)
        )
    }
}
