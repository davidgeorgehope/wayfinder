import Foundation

/// Runs `FileOperating` work on a volume-isolated background queue.
///
/// Listing already uses `FileIOExecutor`. Mutations use the same queues so a
/// stalled share cannot freeze the caller, and a hung volume cannot block work
/// on another disk. Copies are not given the short listing timeout: a large
/// transfer can take longer than a directory read. Cancel unblocks the waiter
/// immediately; the worker stops at the next chunk or item boundary.
public final class ResponsiveFileOperations: @unchecked Sendable {
    private let backend: FileOperating
    private let executor: FileIOExecutor

    public init(
        backend: FileOperating = FileOperations(),
        executor: FileIOExecutor = .shared
    ) {
        self.backend = backend
        self.executor = executor
    }

    public func createUntitledFolder(
        in directory: URL,
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> URL {
        try await run(at: directory, cancellation: cancellation, verb: "Creating folder") {
            try self.backend.createUntitledFolder(in: directory)
        }
    }

    public func createDirectory(
        at url: URL,
        cancellation: IOCancellation = IOCancellation()
    ) async throws {
        try await run(at: url, cancellation: cancellation, verb: "Creating folder") {
            try self.backend.createDirectory(at: url)
        }
    }

    public func rename(
        _ item: URL,
        to newName: String,
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> URL {
        try await run(at: item, cancellation: cancellation, verb: "Renaming") {
            try self.backend.rename(item, to: newName)
        }
    }

    public func duplicate(
        _ items: [URL],
        cancellation: IOCancellation = IOCancellation(),
        onProgress: (@Sendable (FileOperationProgress) -> Void)? = nil
    ) async throws -> [URL] {
        let url = items.first ?? URL(fileURLWithPath: "/")
        return try await run(at: url, cancellation: cancellation, verb: "Duplicating", onProgress: onProgress) {
            try self.backend.duplicate(items)
        }
    }

    public func trash(
        _ items: [URL],
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> [TrashRecord] {
        let url = items.first ?? URL(fileURLWithPath: "/")
        return try await run(at: url, cancellation: cancellation, verb: "Moving to Trash") {
            try self.backend.trash(items)
        }
    }

    public func restore(
        _ records: [TrashRecord],
        cancellation: IOCancellation = IOCancellation()
    ) async throws {
        let url = records.first?.originalURL ?? URL(fileURLWithPath: "/")
        try await run(at: url, cancellation: cancellation, verb: "Putting back") {
            try self.backend.restore(records)
        }
    }

    public func conflicts(
        for items: [URL],
        into destination: URL,
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> [NameConflict] {
        try await run(at: destination, cancellation: cancellation, verb: "Checking names") {
            try self.backend.conflicts(for: items, into: destination)
        }
    }

    public func transfer(
        _ items: [URL],
        into destination: URL,
        mode: TransferMode,
        cancellation: IOCancellation = IOCancellation(),
        onProgress: (@Sendable (FileOperationProgress) -> Void)? = nil,
        resolveConflict: @escaping (NameConflict) -> ConflictResolution
    ) async throws -> TransferOutcome {
        try await run(
            at: destination,
            cancellation: cancellation,
            verb: mode == .copy ? "Copying" : "Moving",
            onProgress: onProgress
        ) {
            try self.backend.transfer(items, into: destination, mode: mode, resolveConflict: resolveConflict)
        }
    }

    public func removeCreated(
        _ urls: [URL],
        cancellation: IOCancellation = IOCancellation()
    ) async throws {
        let url = urls.first ?? URL(fileURLWithPath: "/")
        try await run(at: url, cancellation: cancellation, verb: "Removing") {
            try self.backend.removeCreated(urls)
        }
    }

    public func undoTransfer(
        _ results: [TransferItemResult],
        cancellation: IOCancellation = IOCancellation()
    ) async throws {
        let url = results.first?.destination ?? URL(fileURLWithPath: "/")
        try await run(at: url, cancellation: cancellation, verb: "Undoing") {
            try self.backend.undoTransfer(results)
        }
    }

    private func run<T>(
        at url: URL,
        cancellation: IOCancellation,
        verb: String,
        onProgress: (@Sendable (FileOperationProgress) -> Void)? = nil,
        work: @escaping () throws -> T
    ) async throws -> T {
        let backend = self.backend
        do {
            return try await executor.perform(
                volumeKey: VolumePath.isolationKey(for: url),
                timeout: nil,
                cancellation: cancellation,
                abandonOnCancel: false
            ) {
                try FileOperationThreadGuard.withBackgroundWorker {
                    FileOperationThreadGuard.check(operation: verb)
                    backend.context = FileOperationContext(
                        cancellation: cancellation,
                        verb: verb,
                        onProgress: onProgress
                    )
                    defer { backend.context = FileOperationContext() }
                    try cancellation.throwIfCancelled()
                    return try work()
                }
            }
        } catch FileIOError.cancelled {
            throw FileOperationError.cancelled
        } catch let error as FileOperationError {
            throw error
        } catch {
            throw FileOperations.mapError(error, url: url)
        }
    }
}
