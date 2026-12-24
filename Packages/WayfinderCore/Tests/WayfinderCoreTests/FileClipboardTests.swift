import XCTest
import WayfinderCore

final class FileClipboardTests: XCTestCase {
    private let notes = URL(fileURLWithPath: "/tmp/Home/Documents/Notes.txt")
    private let archive = URL(fileURLWithPath: "/tmp/Home/Downloads/Archive.zip")
    private let folder = URL(fileURLWithPath: "/tmp/Home/Documents")

    func testCutMarksItemsAndSurvivesAFolderChange() {
        let clipboard = FileClipboard()
        clipboard.cut([notes, folder])

        XCTAssertTrue(clipboard.hasPendingCut)
        XCTAssertEqual(clipboard.mode, .cut)
        XCTAssertTrue(clipboard.isPendingCut(notes))
        XCTAssertTrue(clipboard.isPendingCut(folder))
        XCTAssertFalse(clipboard.isPendingCut(archive))
        XCTAssertEqual(clipboard.transferMode(forceMove: false), .move)

        // Navigation does not touch the clipboard; the pending cut is still there.
        XCTAssertEqual(clipboard.pendingCutURLs.map(\.lastPathComponent), ["Notes.txt", "Documents"])
        XCTAssertTrue(clipboard.isPendingCut(notes))
    }

    func testCopyDoesNotMarkItemsAsCutAndPasteCopies() {
        let clipboard = FileClipboard()
        clipboard.copy([notes])

        XCTAssertFalse(clipboard.hasPendingCut)
        XCTAssertFalse(clipboard.isPendingCut(notes))
        XCTAssertEqual(clipboard.mode, .copy)
        XCTAssertEqual(clipboard.transferMode(forceMove: false), .copy)
        XCTAssertEqual(clipboard.transferMode(forceMove: true), .move)
    }

    func testCopyReplacesAPendingCut() {
        let clipboard = FileClipboard()
        clipboard.cut([notes])
        clipboard.copy([archive])

        XCTAssertFalse(clipboard.hasPendingCut)
        XCTAssertFalse(clipboard.isPendingCut(notes))
        XCTAssertEqual(clipboard.urls.map(\.lastPathComponent), ["Archive.zip"])
        XCTAssertEqual(clipboard.transferMode(forceMove: false), .copy)
    }

    func testEscapeClearsAPendingCutAndLeavesACopyAlone() {
        let clipboard = FileClipboard()
        clipboard.cut([notes])
        XCTAssertTrue(clipboard.cancelPendingCut())
        XCTAssertFalse(clipboard.hasPendingCut)
        XCTAssertFalse(clipboard.isPendingCut(notes))
        XCTAssertTrue(clipboard.urls.isEmpty)
        XCTAssertNil(clipboard.transferMode(forceMove: false))

        clipboard.copy([notes])
        XCTAssertFalse(clipboard.cancelPendingCut())
        XCTAssertEqual(clipboard.mode, .copy)
        XCTAssertEqual(clipboard.urls.map(\.lastPathComponent), ["Notes.txt"])
    }

    func testEscapeAfterCutRestoresTheCopyThatPrecededIt() {
        let clipboard = FileClipboard()
        clipboard.copy([notes])
        clipboard.cut([archive])

        XCTAssertTrue(clipboard.hasPendingCut)
        XCTAssertTrue(clipboard.cancelPendingCut())
        XCTAssertFalse(clipboard.hasPendingCut)
        XCTAssertEqual(clipboard.mode, .copy)
        XCTAssertEqual(clipboard.urls.map(\.lastPathComponent), ["Notes.txt"])
        XCTAssertEqual(clipboard.transferMode(forceMove: false), .copy)
        XCTAssertFalse(clipboard.isPendingCut(archive))
    }

    func testEscapeAfterASecondCutStillRestoresTheEarlierCopy() {
        let clipboard = FileClipboard()
        clipboard.copy([notes])
        clipboard.cut([archive])
        clipboard.cut([folder])

        XCTAssertTrue(clipboard.cancelPendingCut())
        XCTAssertEqual(clipboard.mode, .copy)
        XCTAssertEqual(clipboard.urls.map(\.lastPathComponent), ["Notes.txt"])
    }

    func testSuccessfulCutPasteConsumesTheClipboard() {
        let clipboard = FileClipboard()
        clipboard.cut([notes, archive])
        clipboard.notePasteOutcome(completedSources: [notes, archive], stopped: false, mode: .move)

        XCTAssertFalse(clipboard.hasPendingCut)
        XCTAssertTrue(clipboard.urls.isEmpty)
        XCTAssertNil(clipboard.transferMode(forceMove: false))
    }

    func testStoppedCutPasteKeepsItemsThatWereNotMoved() {
        let clipboard = FileClipboard()
        clipboard.cut([notes, archive])
        clipboard.notePasteOutcome(completedSources: [notes], stopped: true, mode: .move)

        XCTAssertTrue(clipboard.hasPendingCut)
        XCTAssertFalse(clipboard.isPendingCut(notes))
        XCTAssertTrue(clipboard.isPendingCut(archive))
    }

    func testCopyPasteLeavesTheClipboardReadyToPasteAgain() {
        let clipboard = FileClipboard()
        clipboard.copy([notes])
        clipboard.notePasteOutcome(completedSources: [notes], stopped: false, mode: .copy)

        XCTAssertEqual(clipboard.mode, .copy)
        XCTAssertEqual(clipboard.urls.map(\.lastPathComponent), ["Notes.txt"])
        XCTAssertEqual(clipboard.transferMode(forceMove: false), .copy)
    }

    func testCutThenOptionPasteIsStillAMove() {
        let clipboard = FileClipboard()
        clipboard.cut([notes])
        XCTAssertEqual(clipboard.transferMode(forceMove: true), .move)
    }
}
