import XCTest
import WayfinderCore

final class FileOperationsTests: XCTestCase {
    private var root: URL!
    private let operations = FileOperations()

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-ops-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: root.appendingPathComponent("Notes.txt"))
        try Data("other".utf8).write(to: root.appendingPathComponent("Documents/Notes.txt"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    func testCreateUntitledFolderAndRename() throws {
        let folder = try operations.createUntitledFolder(in: root)
        XCTAssertEqual(folder.lastPathComponent, "untitled folder")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))

        let second = try operations.createUntitledFolder(in: root)
        XCTAssertEqual(second.lastPathComponent, "untitled folder 2")

        let renamed = try operations.rename(folder, to: "Projects")
        XCTAssertEqual(renamed.lastPathComponent, "Projects")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))
    }

    func testRenameRejectsEmptyDuplicateAndIllegalNames() throws {
        let notes = root.appendingPathComponent("Notes.txt")
        XCTAssertThrowsError(try operations.rename(notes, to: "")) { error in
            XCTAssertEqual(error as? FileOperationError, .invalidName(.empty))
        }
        XCTAssertThrowsError(try operations.rename(notes, to: "Documents")) { error in
            XCTAssertEqual(error as? FileOperationError, .invalidName(.duplicate("Documents")))
        }
        XCTAssertThrowsError(try operations.rename(notes, to: "a/b")) { error in
            XCTAssertEqual(error as? FileOperationError, .invalidName(.invalidCharacters))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testDuplicateUsesCopyNaming() throws {
        let notes = root.appendingPathComponent("Notes.txt")
        let first = try operations.duplicate([notes])
        XCTAssertEqual(first.map(\.lastPathComponent), ["Notes copy.txt"])
        XCTAssertEqual(try String(contentsOf: first[0], encoding: .utf8), "notes")

        let second = try operations.duplicate([notes])
        XCTAssertEqual(second.map(\.lastPathComponent), ["Notes copy 2.txt"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testTrashAndRestoreRoundTrip() throws {
        let notes = root.appendingPathComponent("Notes.txt")
        let records = try operations.trash([notes])
        XCTAssertEqual(records.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: notes.path))
        let trashed = try XCTUnwrap(records[0].trashedURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: trashed.path))

        try operations.restore(records)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
        XCTAssertEqual(try String(contentsOf: notes, encoding: .utf8), "notes")

        let again = try operations.trash([notes])
        XCTAssertFalse(FileManager.default.fileExists(atPath: notes.path))
        try operations.restore(again)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testTrashMultipleItemsAndUndoRestoresAll() throws {
        let notes = root.appendingPathComponent("Notes.txt")
        let documents = root.appendingPathComponent("Documents")
        let records = try operations.trash([notes, documents])
        XCTAssertEqual(records.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: notes.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: documents.path))

        try operations.restore(records)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: documents.appendingPathComponent("Notes.txt").path))
    }

    func testRestoreRefusesToOverwrite() throws {
        let notes = root.appendingPathComponent("Notes.txt")
        let records = try operations.trash([notes])
        try Data("replacement".utf8).write(to: notes)
        XCTAssertThrowsError(try operations.restore(records)) { error in
            XCTAssertEqual(error as? FileOperationError, .restoreBlocked(notes))
        }
        XCTAssertEqual(try String(contentsOf: notes, encoding: .utf8), "replacement")
    }

    func testTransferNeverOverwritesWithoutReplace() throws {
        let source = root.appendingPathComponent("Notes.txt")
        let destination = root.appendingPathComponent("Documents")
        let conflicts = try operations.conflicts(for: [source], into: destination)
        XCTAssertEqual(conflicts.map(\.existingName), ["Notes.txt"])

        let kept = try operations.transfer([source], into: destination, mode: .copy) { _ in .keepBoth }
        XCTAssertEqual(kept.completed.map(\.destination.lastPathComponent), ["Notes 2.txt"])
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Notes.txt"), encoding: .utf8), "other")
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Notes 2.txt"), encoding: .utf8), "notes")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testReplaceTrashesTheExistingItem() throws {
        let source = root.appendingPathComponent("Notes.txt")
        let destination = root.appendingPathComponent("Documents")
        let outcome = try operations.transfer([source], into: destination, mode: .move) { _ in .replace }
        XCTAssertEqual(outcome.completed.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Notes.txt"), encoding: .utf8), "notes")
        let replaced = try XCTUnwrap(outcome.completed[0].replaced?.trashedURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: replaced.path))

        try operations.undoTransfer(outcome.completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Notes.txt"), encoding: .utf8), "other")
    }

    func testStopLeavesRemainingItemsUntouched() throws {
        try Data("two".utf8).write(to: root.appendingPathComponent("Two.txt"))
        try Data("dest-two".utf8).write(to: root.appendingPathComponent("Documents/Two.txt"))
        let destination = root.appendingPathComponent("Documents")
        let items = [root.appendingPathComponent("Notes.txt"), root.appendingPathComponent("Two.txt")]
        var seen = 0
        let outcome = try operations.transfer(items, into: destination, mode: .copy) { _ in
            seen += 1
            return seen == 1 ? .keepBoth : .stop
        }
        XCTAssertTrue(outcome.stopped)
        XCTAssertEqual(outcome.completed.map(\.destination.lastPathComponent), ["Notes 2.txt"])
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Two.txt"), encoding: .utf8), "dest-two")
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Two 2.txt").path))
    }

    func testCannotMoveAFolderIntoItself() throws {
        let documents = root.appendingPathComponent("Documents")
        XCTAssertThrowsError(
            try operations.transfer([documents], into: documents, mode: .move) { _ in .keepBoth }
        ) { error in
            XCTAssertEqual(error as? FileOperationError, .cannotMoveIntoItself(documents))
        }
    }

    func testSameFolderCopyUsesDuplicateNaming() throws {
        let notes = root.appendingPathComponent("Notes.txt")
        let outcome = try operations.transfer([notes], into: root, mode: .copy) { _ in
            XCTFail("Same-folder copy should not ask about a conflict")
            return .stop
        }
        XCTAssertEqual(outcome.completed.map(\.destination.lastPathComponent), ["Notes copy.txt"])
    }
}
