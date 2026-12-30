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

    func testCancelAfterReplacePutsTheExistingDestinationBack() throws {
        let source = root.appendingPathComponent("Notes.txt")
        try Data(repeating: 0x6e, count: 800_000).write(to: source)
        let destination = root.appendingPathComponent("Documents")
        let existing = destination.appendingPathComponent("Notes.txt")
        let cancellation = IOCancellation()
        operations.copyChunkDelay = 0.02
        operations.context = FileOperationContext(
            cancellation: cancellation,
            verb: "Copying",
            onProgress: { progress in
                if progress.completedBytes > 0 {
                    cancellation.cancel()
                }
            }
        )

        XCTAssertThrowsError(
            try operations.transfer([source], into: destination, mode: .copy) { _ in .replace }
        ) { error in
            XCTAssertEqual(error as? FileOperationError, .cancelled)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: existing.path))
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "other")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        operations.copyChunkDelay = 0
        operations.context = FileOperationContext()
    }

    func testFailedReplacePutsTheExistingFolderBack() throws {
        let sourceFolder = root.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
        try Data("fresh".utf8).write(to: sourceFolder.appendingPathComponent("Notes.txt"))
        let destination = root.appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: destination.appendingPathComponent("Incoming"), withIntermediateDirectories: true)
        try Data("keep-me".utf8).write(to: destination.appendingPathComponent("Incoming/Keep.txt"))

        // Force a cross-volume copy so verification runs after Replace.
        let remoteStyle = FileOperations(
            volumeIdentifier: { url in
                PathCoverage.covers(root: destination, candidate: url) ? "dest" : "src"
            },
            copyVerifier: { _, _ in
                throw FileOperationError.copyVerificationFailed(sourceFolder)
            }
        )

        XCTAssertThrowsError(
            try remoteStyle.transfer([sourceFolder], into: destination, mode: .move) { _ in .replace }
        )
        let restored = destination.appendingPathComponent("Incoming/Keep.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: restored.path), "Replace must not permanently destroy the existing folder")
        XCTAssertEqual(try String(contentsOf: restored, encoding: .utf8), "keep-me")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceFolder.appendingPathComponent("Notes.txt").path))
    }

    func testCancelDuringCrossVolumeMoveLeavesTheSourceInPlace() throws {
        let remote = root.appendingPathComponent("RemoteVolume", isDirectory: true)
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("Notes.txt")
        try Data(repeating: 0x6e, count: 800_000).write(to: source)
        let operations = FileOperations(volumeIdentifier: volumeID(remote: remote))
        let cancellation = IOCancellation()
        operations.copyChunkDelay = 0.02
        operations.context = FileOperationContext(
            cancellation: cancellation,
            verb: "Moving",
            onProgress: { progress in
                if progress.completedBytes > 0 {
                    cancellation.cancel()
                }
            }
        )

        XCTAssertThrowsError(
            try operations.transfer([source], into: remote, mode: .move) { _ in .keepBoth }
        ) { error in
            XCTAssertEqual(error as? FileOperationError, .cancelled)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual((try? Data(contentsOf: source))?.count, 800_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: remote.appendingPathComponent("Notes.txt").path))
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

    func testSameVolumeMoveRenamesWithoutLeavingTheSource() throws {
        let operations = FileOperations(volumeIdentifier: { _ in "same-volume" })
        let source = root.appendingPathComponent("Notes.txt")
        let destination = root.appendingPathComponent("Documents")
        XCTAssertFalse(operations.requiresCopyThenDelete(from: source, to: destination))

        let outcome = try operations.transfer([source], into: destination, mode: .move) { _ in .replace }
        XCTAssertEqual(outcome.completed.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Notes.txt"), encoding: .utf8), "notes")
    }

    func testCrossVolumeMoveCopiesVerifiesThenDeletesTheSource() throws {
        let remote = root.appendingPathComponent("RemoteVolume", isDirectory: true)
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: remote.appendingPathComponent("Nested"), withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: root.appendingPathComponent("Documents/Projects.txt"))

        let operations = FileOperations(volumeIdentifier: volumeID(remote: remote))
        let file = root.appendingPathComponent("Notes.txt")
        let folder = root.appendingPathComponent("Documents")
        XCTAssertTrue(operations.requiresCopyThenDelete(from: file, to: remote))
        XCTAssertTrue(operations.copiesMatch(file, file))

        let movedFile = try operations.transfer([file], into: remote, mode: .move) { _ in .keepBoth }
        XCTAssertEqual(movedFile.completed.map(\.destination.lastPathComponent), ["Notes.txt"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try String(contentsOf: remote.appendingPathComponent("Notes.txt"), encoding: .utf8), "notes")

        let movedFolder = try operations.transfer([folder], into: remote.appendingPathComponent("Nested"), mode: .move) { _ in .keepBoth }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(
            try String(contentsOf: remote.appendingPathComponent("Nested/Documents/Notes.txt"), encoding: .utf8),
            "other"
        )
        XCTAssertEqual(movedFolder.completed.first?.mode, .move)

        try operations.undoTransfer(movedFile.completed + movedFolder.completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Notes.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: remote.appendingPathComponent("Notes.txt").path))
    }

    func testCrossVolumeMoveKeepsTheSourceWhenTheCopyDoesNotVerify() throws {
        let remote = root.appendingPathComponent("RemoteVolume", isDirectory: true)
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("Notes.txt")
        let operations = FileOperations(
            volumeIdentifier: volumeID(remote: remote),
            copyVerifier: { _, _ in
                throw FileOperationError.copyVerificationFailed(source)
            }
        )

        XCTAssertThrowsError(
            try operations.transfer([source], into: remote, mode: .move) { _ in .keepBoth }
        ) { error in
            XCTAssertEqual(error as? FileOperationError, .copyVerificationFailed(source))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "notes")
        XCTAssertFalse(FileManager.default.fileExists(atPath: remote.appendingPathComponent("Notes.txt").path))
    }

    func testCopiesMatchDetectsAChangedFile() throws {
        let source = root.appendingPathComponent("Notes.txt")
        let copy = root.appendingPathComponent("Notes-copy.txt")
        try FileManager.default.copyItem(at: source, to: copy)
        XCTAssertTrue(operations.copiesMatch(source, copy))
        try Data("changed".utf8).write(to: copy)
        XCTAssertFalse(operations.copiesMatch(source, copy))
    }

    private func volumeID(remote: URL) -> (URL) -> String? {
        { url in
            PathCoverage.covers(root: remote, candidate: url) ? "remote" : "local"
        }
    }
}
