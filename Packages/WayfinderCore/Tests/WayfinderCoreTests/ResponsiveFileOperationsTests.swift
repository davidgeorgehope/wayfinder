import XCTest
@testable import WayfinderCore

/// Records which thread the backend ran on and can delay or hang.
private final class ScriptedFileOperations: FileOperating {
    var context = FileOperationContext()
    var delay: TimeInterval = 0
    var hang = false
    var failure: Error?
    var ranOnMainThread = false
    var started = DispatchSemaphore(value: 0)
    private let inner = FileOperations()

    private func prepare() throws {
        ranOnMainThread = ranOnMainThread || Thread.isMainThread
        started.signal()
        inner.context = context
        if hang {
            while !context.cancellation.isCancelled {
                Thread.sleep(forTimeInterval: 0.02)
            }
            throw FileOperationError.cancelled
        }
        if delay > 0 {
            let deadline = Date().addingTimeInterval(delay)
            while Date() < deadline {
                try context.throwIfCancelled()
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        if let failure {
            throw failure
        }
    }

    func createUntitledFolder(in directory: URL) throws -> URL {
        try prepare()
        return try inner.createUntitledFolder(in: directory)
    }

    func createDirectory(at url: URL) throws {
        try prepare()
        try inner.createDirectory(at: url)
    }

    func rename(_ item: URL, to newName: String) throws -> URL {
        try prepare()
        return try inner.rename(item, to: newName)
    }

    func duplicate(_ items: [URL]) throws -> [URL] {
        try prepare()
        inner.context = context
        return try inner.duplicate(items)
    }

    func trash(_ items: [URL]) throws -> [TrashRecord] {
        try prepare()
        return try inner.trash(items)
    }

    func restore(_ records: [TrashRecord]) throws {
        try prepare()
        try inner.restore(records)
    }

    func conflicts(for items: [URL], into destination: URL) throws -> [NameConflict] {
        try inner.conflicts(for: items, into: destination)
    }

    func transfer(
        _ items: [URL],
        into destination: URL,
        mode: TransferMode,
        resolveConflict: (NameConflict) -> ConflictResolution
    ) throws -> TransferOutcome {
        try prepare()
        inner.context = context
        return try inner.transfer(items, into: destination, mode: mode, resolveConflict: resolveConflict)
    }

    func removeCreated(_ urls: [URL]) throws {
        try prepare()
        try inner.removeCreated(urls)
    }

    func undoTransfer(_ results: [TransferItemResult]) throws {
        try prepare()
        try inner.undoTransfer(results)
    }
}

final class ResponsiveFileOperationsTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-async-ops-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: root.appendingPathComponent("Notes.txt"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Documents"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    func testSlowRenameDoesNotBlockTheMainActor() async throws {
        let backend = ScriptedFileOperations()
        backend.delay = 0.8
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        let notes = root.appendingPathComponent("Notes.txt")
        let mainActorStayedFree = expectation(description: "main actor handled other work")

        let rename = Task {
            try await operations.rename(notes, to: "Renamed.txt")
        }

        await MainActor.run {
            mainActorStayedFree.fulfill()
        }
        await fulfillment(of: [mainActorStayedFree], timeout: 0.35)
        let renamed = try await rename.value
        XCTAssertEqual(renamed.lastPathComponent, "Renamed.txt")
        XCTAssertFalse(backend.ranOnMainThread, "File operations must not run on the main thread")
    }

    func testSlowDuplicateDoesNotBlockTheCallerThread() async throws {
        let backend = ScriptedFileOperations()
        backend.delay = 0.8
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        let notes = root.appendingPathComponent("Notes.txt")
        let caller = DispatchQueue(label: "wayfinder.test.fileops.caller")
        let callerStayedFree = expectation(description: "caller handled other work")
        let finished = expectation(description: "duplicate finished")

        caller.async {
            Task {
                _ = try? await operations.duplicate([notes])
                finished.fulfill()
            }
            caller.async {
                callerStayedFree.fulfill()
            }
        }

        await fulfillment(of: [callerStayedFree], timeout: 0.4)
        await fulfillment(of: [finished], timeout: 3)
        XCTAssertFalse(backend.ranOnMainThread)
    }

    func testHungTrashCanBeCancelledWithoutWaitingForTheVolume() async throws {
        let backend = ScriptedFileOperations()
        backend.hang = true
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        let notes = root.appendingPathComponent("Notes.txt")
        let cancellation = IOCancellation()
        let finished = expectation(description: "trash ends")
        var caught: Error?
        Task {
            do {
                _ = try await operations.trash([notes], cancellation: cancellation)
            } catch {
                caught = error
            }
            finished.fulfill()
        }
        XCTAssertEqual(backend.started.wait(timeout: .now() + 2), .success)
        let began = CFAbsoluteTimeGetCurrent()
        cancellation.cancel()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - began, 1.5)
        XCTAssertEqual(caught as? FileOperationError, .cancelled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testPasteCopyReportsProgress() async throws {
        let source = root.appendingPathComponent("Notes.txt")
        try Data(repeating: 0x61, count: 400_000).write(to: source)
        let destination = root.appendingPathComponent("Documents")
        let operations = ResponsiveFileOperations(backend: FileOperations(), executor: FileIOExecutor())
        let cancellation = IOCancellation()
        var sawProgress = false
        let outcome = try await operations.transfer(
            [source],
            into: destination,
            mode: .copy,
            cancellation: cancellation,
            onProgress: { _ in sawProgress = true }
        ) { _ in .keepBoth }
        XCTAssertEqual(outcome.completed.count, 1)
        XCTAssertTrue(sawProgress)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Notes.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testBackendRunsOffTheMainThread() async throws {
        let backend = ScriptedFileOperations()
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        _ = try await operations.duplicate([root.appendingPathComponent("Notes.txt")])
        XCTAssertFalse(backend.ranOnMainThread)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Notes copy.txt").path))
    }

    func testPermissionDeniedAndVolumeGoneAreMapped() {
        let denied = FileOperations.mapError(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError),
            url: root.appendingPathComponent("Notes.txt")
        )
        XCTAssertEqual(denied, .permissionDenied(root.appendingPathComponent("Notes.txt")))

        let missingShare = URL(fileURLWithPath: "/Volumes/MissingShare/Notes.txt")
        let gone = FileOperations.mapError(
            NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)),
            url: missingShare
        )
        XCTAssertEqual(gone, .volumeGone(missingShare))
    }

    func testRenameCollisionStillThrowsDuplicateName() async throws {
        try Data("other".utf8).write(to: root.appendingPathComponent("Documents/Notes.txt"))
        let operations = ResponsiveFileOperations(backend: FileOperations(), executor: FileIOExecutor())
        do {
            _ = try await operations.rename(root.appendingPathComponent("Notes.txt"), to: "Documents")
            XCTFail("rename onto an existing name should fail")
        } catch let error as FileOperationError {
            XCTAssertEqual(error, .invalidName(.duplicate("Documents")))
        }
    }

    func testCancelledCopyRemovesPartialDestinationAndKeepsSource() async throws {
        let sourceDir = root.appendingPathComponent("Source", isDirectory: true)
        let destination = root.appendingPathComponent("Destination", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let source = sourceDir.appendingPathComponent("Payload.bin")
        try Data(repeating: 0x5a, count: 2_000_000).write(to: source)
        let preexisting = destination.appendingPathComponent("Keep.txt")
        try Data("keep".utf8).write(to: preexisting)

        let backend = FileOperations()
        backend.copyChunkDelay = 0.03
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        let cancellation = IOCancellation()
        let destFile = destination.appendingPathComponent("Payload.bin")
        let finished = expectation(description: "copy ends")
        var caught: Error?
        Task {
            do {
                _ = try await operations.transfer(
                    [source],
                    into: destination,
                    mode: .copy,
                    cancellation: cancellation
                ) { _ in .keepBoth }
            } catch {
                caught = error
            }
            finished.fulfill()
        }

        try await waitUntilExists(destFile)
        cancellation.cancel()
        await fulfillment(of: [finished], timeout: 4)
        XCTAssertEqual(caught as? FileOperationError, .cancelled)
        try await waitUntilMissing(destFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "Cancel must leave the source intact")
        XCTAssertEqual(try String(contentsOf: preexisting, encoding: .utf8), "keep")
        XCTAssertFalse(FileManager.default.fileExists(atPath: destFile.path), "Cancel must remove the partial copy")
    }

    func testCancelledDuplicateRemovesTheCopyAndKeepsTheOriginal() async throws {
        let notes = root.appendingPathComponent("Notes.txt")
        try Data(repeating: 0x5a, count: 2_000_000).write(to: notes)
        let backend = FileOperations()
        backend.copyChunkDelay = 0.03
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        let cancellation = IOCancellation()
        let copy = root.appendingPathComponent("Notes copy.txt")
        let finished = expectation(description: "duplicate ends")
        var caught: Error?
        Task {
            do {
                _ = try await operations.duplicate([notes], cancellation: cancellation)
            } catch {
                caught = error
            }
            finished.fulfill()
        }

        try await waitUntilExists(copy)
        cancellation.cancel()
        await fulfillment(of: [finished], timeout: 4)
        XCTAssertEqual(caught as? FileOperationError, .cancelled)
        try await waitUntilMissing(copy)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path), "Cancel must remove the partial duplicate")
    }

    func testCancelledMoveKeepsTheSourceAndRemovesThePartialDestination() async throws {
        let sourceDir = root.appendingPathComponent("Source", isDirectory: true)
        let destination = root.appendingPathComponent("Destination", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let source = sourceDir.appendingPathComponent("Payload.bin")
        try Data(repeating: 0x5a, count: 2_000_000).write(to: source)

        let backend = FileOperations(volumeIdentifier: { url in
            url.path.contains("/Destination") ? "dest-volume" : "source-volume"
        })
        backend.copyChunkDelay = 0.03
        let operations = ResponsiveFileOperations(backend: backend, executor: FileIOExecutor())
        let cancellation = IOCancellation()
        let destFile = destination.appendingPathComponent("Payload.bin")
        let finished = expectation(description: "move ends")
        var caught: Error?
        Task {
            do {
                _ = try await operations.transfer(
                    [source],
                    into: destination,
                    mode: .move,
                    cancellation: cancellation
                ) { _ in .keepBoth }
            } catch {
                caught = error
            }
            finished.fulfill()
        }

        try await waitUntilExists(destFile)
        cancellation.cancel()
        await fulfillment(of: [finished], timeout: 4)
        XCTAssertEqual(caught as? FileOperationError, .cancelled)
        try await waitUntilMissing(destFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "A cancelled move must keep the source")
        XCTAssertEqual(try Data(contentsOf: source).count, 2_000_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destFile.path), "Cancel must remove the partial move destination")
    }

    func testUndoDuplicateAfterAsyncCopy() async throws {
        let notes = root.appendingPathComponent("Notes.txt")
        let operations = ResponsiveFileOperations(backend: FileOperations(), executor: FileIOExecutor())
        let copies = try await operations.duplicate([notes])
        XCTAssertEqual(copies.map(\.lastPathComponent), ["Notes copy.txt"])
        try await operations.removeCreated(copies)
        XCTAssertFalse(FileManager.default.fileExists(atPath: copies[0].path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    private func waitUntilExists(_ url: URL, timeout: TimeInterval = 3) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: url.path) { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("\(url.lastPathComponent) did not appear")
    }

    private func waitUntilMissing(_ url: URL, timeout: TimeInterval = 3) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !FileManager.default.fileExists(atPath: url.path) { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
