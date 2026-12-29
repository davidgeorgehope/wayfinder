import Foundation

/// Progress for a copy, duplicate, or cross-volume move.
public struct FileOperationProgress: Equatable, Sendable {
    public var verb: String
    public var currentName: String
    public var completedBytes: Int64
    public var totalBytes: Int64
    public var completedItems: Int
    public var totalItems: Int

    public init(
        verb: String,
        currentName: String,
        completedBytes: Int64,
        totalBytes: Int64,
        completedItems: Int,
        totalItems: Int
    ) {
        self.verb = verb
        self.currentName = currentName
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
        self.completedItems = completedItems
        self.totalItems = totalItems
    }

    public var fractionCompleted: Double {
        if totalBytes > 0 {
            return min(1, Double(completedBytes) / Double(totalBytes))
        }
        if totalItems > 0 {
            return min(1, Double(completedItems) / Double(totalItems))
        }
        return 0
    }

    public var statusText: String {
        if currentName.isEmpty {
            return verb
        }
        return "\(verb) “\(currentName)”"
    }
}

/// Cooperative cancel and progress for a filesystem mutation.
public final class FileOperationContext: @unchecked Sendable {
    public var cancellation: IOCancellation
    public var onProgress: (@Sendable (FileOperationProgress) -> Void)?
    public var verb: String

    public init(
        cancellation: IOCancellation = IOCancellation(),
        verb: String = "Working",
        onProgress: (@Sendable (FileOperationProgress) -> Void)? = nil
    ) {
        self.cancellation = cancellation
        self.verb = verb
        self.onProgress = onProgress
    }

    public func throwIfCancelled() throws {
        if cancellation.isCancelled {
            throw FileOperationError.cancelled
        }
    }

    public func report(_ progress: FileOperationProgress) {
        onProgress?(progress)
    }
}

/// Filesystem mutations. Production code runs these off the main thread.
public protocol FileOperating: AnyObject {
    var context: FileOperationContext { get set }

    func createUntitledFolder(in directory: URL) throws -> URL
    func createDirectory(at url: URL) throws
    func rename(_ item: URL, to newName: String) throws -> URL
    func duplicate(_ items: [URL]) throws -> [URL]
    func trash(_ items: [URL]) throws -> [TrashRecord]
    func restore(_ records: [TrashRecord]) throws
    func conflicts(for items: [URL], into destination: URL) throws -> [NameConflict]
    func transfer(
        _ items: [URL],
        into destination: URL,
        mode: TransferMode,
        resolveConflict: (NameConflict) -> ConflictResolution
    ) throws -> TransferOutcome
    func removeCreated(_ urls: [URL]) throws
    func undoTransfer(_ results: [TransferItemResult]) throws
}
