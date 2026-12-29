import Foundation
import WayfinderCore

enum DemoFixture {
    static let unresponsiveFolderName = "UnresponsiveShare"
    static let externalDiskName = "ExternalDisk"
    static let scrollFolderName = "ScrollLab"

    /// A tiny home folder inside the app container so UI tests can navigate
    /// without a sandbox bookmark or an Open panel.
    static func makeHome() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WayfinderUITestHome", isDirectory: true)
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: documents.appendingPathComponent("Projects"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Downloads/Inbox"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Desktop"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent(unresponsiveFolderName), withIntermediateDirectories: true)
        let disk = root.appendingPathComponent(externalDiskName, isDirectory: true)
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        try Data("disk".utf8).write(to: disk.appendingPathComponent("Readme.txt"))
        let scroll = root.appendingPathComponent(scrollFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: scroll, withIntermediateDirectories: true)
        for index in 1...36 {
            let name = String(format: "Item-%02d.txt", index)
            try Data("row".utf8).write(to: scroll.appendingPathComponent(name))
        }
        // Keep Documents large enough that the Home sunburst still labels that wedge
        // after ScrollLab and CopyLab add other files.
        try Data(repeating: 0x61, count: 8_000_000).write(to: documents.appendingPathComponent("Notes.txt"))
        try Data("zip".utf8).write(to: root.appendingPathComponent("Downloads/Archive.zip"))
        let copyLab = root.appendingPathComponent("CopyLab", isDirectory: true)
        try FileManager.default.createDirectory(at: copyLab.appendingPathComponent("Source"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: copyLab.appendingPathComponent("Destination"), withIntermediateDirectories: true)
        try Data(repeating: 0x70, count: 1_200_000).write(to: copyLab.appendingPathComponent("Source/Payload.bin"))
        return root
    }
}

#if DEBUG
/// UI-test listing that hangs inside `UnresponsiveShare` until the timeout
/// fires, so Home can be tested from a "not responding" location.
struct UITestDirectoryReader: DirectoryReading {
    func readDirectory(
        at url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) throws -> [DirectoryItem] {
        if url.path.contains("/\(DemoFixture.unresponsiveFolderName)") {
            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline {
                if cancellation.isCancelled {
                    throw FileIOError.cancelled
                }
                Thread.sleep(forTimeInterval: 0.05)
            }
            throw FileIOError.timedOut
        }
        return try LiveDirectoryReader().readDirectory(
            at: url,
            includingHidden: includingHidden,
            cancellation: cancellation
        )
    }
}

/// UI-test backend that can delay, hang, or fail mutations so the window
/// can be checked while a slow volume would otherwise freeze the main thread.
final class UITestFileOperations: FileOperating {
    var context = FileOperationContext()
    private let inner = FileOperations()
    private let delay: TimeInterval
    private let hang: Bool
    private let failure: FileOperationError?

    init(delay: TimeInterval = 0, hang: Bool = false, failure: FileOperationError? = nil) {
        self.delay = delay
        self.hang = hang
        self.failure = failure
    }

    static func make(arguments: [String]) -> FileOperating {
        if arguments.contains("--hang-file-operations") {
            return UITestFileOperations(hang: true)
        }
        if arguments.contains("--slow-file-operations") {
            return UITestFileOperations(delay: 1.6)
        }
        if arguments.contains("--slow-chunk-copy") {
            return BlockingCopyFileOperations()
        }
        if arguments.contains("--file-operation-permission-denied") {
            return UITestFileOperations(failure: .permissionDenied(URL(fileURLWithPath: "/Locked/Secret.txt")))
        }
        if arguments.contains("--file-operation-volume-gone") {
            return UITestFileOperations(failure: .volumeGone(URL(fileURLWithPath: "/Volumes/MissingShare")))
        }
        return FileOperations()
    }

    private func prepare() throws {
        inner.context = context
        if hang {
            while !context.cancellation.isCancelled {
                Thread.sleep(forTimeInterval: 0.05)
            }
            throw FileOperationError.cancelled
        }
        if delay > 0 {
            let deadline = Date().addingTimeInterval(delay)
            while Date() < deadline {
                try context.throwIfCancelled()
                Thread.sleep(forTimeInterval: 0.05)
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

/// UI-test copy that writes a partial destination, then waits until Cancel
/// or a long timeout. Size and chunk delay are not reliable on a fast CI disk.
final class BlockingCopyFileOperations: FileOperating {
    var context = FileOperationContext()
    private let inner = FileOperations()
    private let timeout: TimeInterval = 30

    func createUntitledFolder(in directory: URL) throws -> URL {
        inner.context = context
        return try inner.createUntitledFolder(in: directory)
    }

    func createDirectory(at url: URL) throws {
        inner.context = context
        try inner.createDirectory(at: url)
    }

    func rename(_ item: URL, to newName: String) throws -> URL {
        inner.context = context
        return try inner.rename(item, to: newName)
    }

    func duplicate(_ items: [URL]) throws -> [URL] {
        inner.context = context
        var created: [URL] = []
        for item in items {
            let parent = item.deletingLastPathComponent()
            let name = FileNameRules.duplicateName(
                for: item.lastPathComponent,
                isDirectory: false,
                existing: (try? inner.existingNames(in: parent)) ?? []
            )
            let destination = parent.appendingPathComponent(name)
            try blockAfterPartialWrite(from: item, to: destination)
            created.append(destination)
        }
        return created
    }

    func trash(_ items: [URL]) throws -> [TrashRecord] {
        inner.context = context
        return try inner.trash(items)
    }

    func restore(_ records: [TrashRecord]) throws {
        inner.context = context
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
        inner.context = context
        var completed: [TransferItemResult] = []
        for item in items {
            let target = destination.appendingPathComponent(item.lastPathComponent)
            try blockAfterPartialWrite(from: item, to: target)
            completed.append(TransferItemResult(source: item, destination: target, mode: mode))
        }
        return TransferOutcome(completed: completed, stopped: false)
    }

    func removeCreated(_ urls: [URL]) throws {
        inner.context = context
        try inner.removeCreated(urls)
    }

    func undoTransfer(_ results: [TransferItemResult]) throws {
        inner.context = context
        try inner.undoTransfer(results)
    }

    private func blockAfterPartialWrite(from source: URL, to destination: URL) throws {
        try context.throwIfCancelled()
        let data = (try? Data(contentsOf: source)) ?? Data()
        let partial = data.prefix(max(1, min(data.count, 64 * 1024)))
        try Data(partial).write(to: destination)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if context.cancellation.isCancelled {
                try? FileManager.default.removeItem(at: destination)
                throw FileOperationError.cancelled
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        try data.write(to: destination)
    }
}
#endif
