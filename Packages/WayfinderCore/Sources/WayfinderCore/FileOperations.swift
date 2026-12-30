import Foundation

public struct TrashRecord: Equatable, Sendable {
    public var originalURL: URL
    public var trashedURL: URL?

    public init(originalURL: URL, trashedURL: URL?) {
        self.originalURL = originalURL
        self.trashedURL = trashedURL
    }
}

public enum TransferMode: String, Equatable, Sendable {
    case move
    case copy
}

public enum ConflictResolution: String, Equatable, Sendable {
    case keepBoth
    case replace
    case stop
}

public struct NameConflict: Equatable, Sendable {
    public var source: URL
    public var destination: URL
    public var existingName: String

    public init(source: URL, destination: URL, existingName: String) {
        self.source = source
        self.destination = destination
        self.existingName = existingName
    }
}

public struct TransferItemResult: Equatable, Sendable {
    public var source: URL
    public var destination: URL
    public var mode: TransferMode
    public var replaced: TrashRecord?

    public init(source: URL, destination: URL, mode: TransferMode, replaced: TrashRecord? = nil) {
        self.source = source
        self.destination = destination
        self.mode = mode
        self.replaced = replaced
    }
}

public struct TransferOutcome: Equatable, Sendable {
    public var completed: [TransferItemResult]
    public var stopped: Bool

    public init(completed: [TransferItemResult], stopped: Bool) {
        self.completed = completed
        self.stopped = stopped
    }
}

public enum FileOperationError: Error, Equatable, LocalizedError {
    case invalidName(FileNameError)
    case notFound(URL)
    case destinationNotFolder(URL)
    case cannotMoveIntoItself(URL)
    case restoreBlocked(URL)
    case copyVerificationFailed(URL)
    case permissionDenied(URL)
    case volumeGone(URL)
    case cancelled
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidName(let error):
            return error.errorDescription
        case .notFound(let url):
            return "“\(url.lastPathComponent)” could not be found."
        case .destinationNotFolder:
            return "The destination is not a folder."
        case .cannotMoveIntoItself(let url):
            return "“\(url.lastPathComponent)” can’t be moved into itself."
        case .restoreBlocked(let url):
            return "Couldn’t put “\(url.lastPathComponent)” back because that name is already taken."
        case .copyVerificationFailed(let url):
            return "The copy of “\(url.lastPathComponent)” did not match the original, so the original was left in place."
        case .permissionDenied(let url):
            return "Wayfinder doesn’t have permission to change “\(url.lastPathComponent)”."
        case .volumeGone(let url):
            let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
            return "“\(name)” is no longer available. The disk or share may have been disconnected."
        case .cancelled:
            return "The file operation was cancelled."
        case .failed(let detail):
            return detail
        }
    }
}

/// Filesystem mutations used by the list, the sunburst, and unit tests.
/// Never overwrites a destination unless the caller chose Replace.
public final class FileOperations: FileOperating {
    public typealias VolumeIdentifier = (URL) -> String?
    public typealias CopyVerifier = (URL, URL) throws -> Void

    private let fileManager: FileManager
    private let volumeIdentifier: VolumeIdentifier
    private let copyVerifier: CopyVerifier?
    public var context = FileOperationContext()
    /// Test hook so a cancel can land between chunks. Production leaves this at 0.
    public var copyChunkDelay: TimeInterval = 0
    /// Destination items created by the current copy, duplicate, or cross-volume move.
    private var createdDestinations: [(source: URL, destination: URL)] = []
    /// Item moved to the Trash for an in-progress Replace. Restored if that
    /// copy or move is cancelled or fails, so the original destination stays.
    private var pendingReplaced: TrashRecord?

    public init(
        fileManager: FileManager = .default,
        volumeIdentifier: @escaping VolumeIdentifier = FileOperations.defaultVolumeIdentifier,
        copyVerifier: CopyVerifier? = nil
    ) {
        self.fileManager = fileManager
        self.volumeIdentifier = volumeIdentifier
        self.copyVerifier = copyVerifier
    }

    /// Volume UUID when the filesystem reports one, otherwise the volume URL.
    /// A destination file that does not exist yet uses the nearest existing parent.
    public static func defaultVolumeIdentifier(for url: URL) -> String? {
        FileOperationThreadGuard.check(operation: "volumeIdentifier")
        let existing = existingAncestor(of: url)
        let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeURLKey, .volumeIdentifierKey]
        guard let values = try? existing.resourceValues(forKeys: keys) else { return nil }
        if let uuid = values.volumeUUIDString, !uuid.isEmpty {
            return uuid
        }
        if let volume = values.volume {
            return volume.standardizedFileURL.path
        }
        if let identifier = values.volumeIdentifier {
            return String(describing: identifier)
        }
        return nil
    }

    private static func existingAncestor(of url: URL) -> URL {
        var current = url
        let fileManager = FileManager.default
        while !fileManager.fileExists(atPath: current.path) {
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return current
    }

    public static func mapError(_ error: Error, url: URL) -> FileOperationError {
        if let operation = error as? FileOperationError {
            return operation
        }
        if let io = error as? FileIOError {
            switch io {
            case .cancelled:
                return .cancelled
            case .timedOut, .unresponsive:
                return .volumeGone(url)
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            switch nsError.code {
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError:
                return .permissionDenied(url)
            case NSFileWriteFileExistsError:
                return .invalidName(.duplicate(url.lastPathComponent))
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
                return volumeLooksGone(url) ? .volumeGone(url) : .notFound(url)
            default:
                break
            }
        }
        if nsError.domain == NSPOSIXErrorDomain {
            switch nsError.code {
            case Int(EACCES), Int(EPERM):
                return .permissionDenied(url)
            case Int(ENOENT):
                return volumeLooksGone(url) ? .volumeGone(url) : .notFound(url)
            case Int(ENXIO), Int(ENODEV), Int(ENOTCONN), Int(ESTALE):
                return .volumeGone(url)
            case Int(EEXIST):
                return .invalidName(.duplicate(url.lastPathComponent))
            default:
                break
            }
        }
        if VolumePath.isExternal(url), volumeLooksGone(url) {
            return .volumeGone(url)
        }
        return .failed(error.localizedDescription)
    }

    private static func volumeLooksGone(_ url: URL) -> Bool {
        if VolumePath.isExternal(url), let root = VolumePath.externalRoot(forPath: url.standardizedFileURL.path) {
            return !FileManager.default.fileExists(atPath: root)
        }
        let parent = url.deletingLastPathComponent()
        return !FileManager.default.fileExists(atPath: parent.path) && VolumePath.isExternal(parent)
    }

    /// True when a move must copy, verify, then delete because the volumes differ.
    public func requiresCopyThenDelete(from source: URL, to destination: URL) -> Bool {
        let sourceID = volumeIdentifier(source)
        let destinationID = volumeIdentifier(destination)
        switch (sourceID, destinationID) {
        case let (sourceVolume?, destinationVolume?):
            return sourceVolume != destinationVolume
        case (nil, nil):
            return false
        default:
            return true
        }
    }

    public func existingNames(in directory: URL) throws -> Set<String> {
        try prepare(directory)
        do {
            let urls = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: []
            )
            return Set(urls.map(\.lastPathComponent))
        } catch {
            throw Self.mapError(error, url: directory)
        }
    }

    public func createUntitledFolder(in directory: URL) throws -> URL {
        try prepare(directory)
        try ensureDirectory(directory)
        let name = FileNameRules.untitledFolderName(existing: try existingNames(in: directory))
        let url = directory.appendingPathComponent(name, isDirectory: true)
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            throw Self.mapError(error, url: url)
        }
        return url
    }

    public func createDirectory(at url: URL) throws {
        try prepare(url)
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            throw Self.mapError(error, url: url)
        }
    }

    public func rename(_ item: URL, to newName: String) throws -> URL {
        try prepare(item)
        if let error = FileNameRules.validate(newName) {
            throw FileOperationError.invalidName(error)
        }
        let parent = item.deletingLastPathComponent()
        let destination = parent.appendingPathComponent(newName)
        if item.lastPathComponent == newName {
            return item
        }
        let names = try existingNames(in: parent)
        let sameItem = item.lastPathComponent.compare(newName, options: [.caseInsensitive, .literal]) == .orderedSame
        if !sameItem, FileNameRules.contains(names, newName) {
            throw FileOperationError.invalidName(.duplicate(newName))
        }
        if !fileManager.fileExists(atPath: item.path) {
            throw missingItem(item)
        }
        do {
            try fileManager.moveItem(at: item, to: destination)
        } catch {
            throw Self.mapError(error, url: item)
        }
        return destination
    }

    public func duplicate(_ items: [URL]) throws -> [URL] {
        createdDestinations.removeAll()
        var created: [URL] = []
        let totalBytes = items.reduce(Int64(0)) { $0 + byteSize(of: $1) }
        var completedBytes: Int64 = 0
        for (index, item) in items.enumerated() {
            try throwIfCancelledCleaningUp()
            try prepare(item)
            guard fileManager.fileExists(atPath: item.path) else {
                throw missingItem(item)
            }
            let parent = item.deletingLastPathComponent()
            var names = try existingNames(in: parent)
            let isDirectory = isDirectory(item)
            let name = FileNameRules.duplicateName(
                for: item.lastPathComponent,
                isDirectory: isDirectory,
                existing: names
            )
            let destination = parent.appendingPathComponent(name, isDirectory: isDirectory)
            reportProgress(
                currentName: item.lastPathComponent,
                completedBytes: completedBytes,
                totalBytes: totalBytes,
                completedItems: index,
                totalItems: items.count
            )
            rememberCreated(source: item, destination: destination)
            do {
                try copyItem(
                    at: item,
                    to: destination,
                    completedBytes: &completedBytes,
                    totalBytes: totalBytes,
                    completedItems: index,
                    totalItems: items.count
                )
            } catch {
                cleanupCreatedDestinations()
                throw Self.mapError(error, url: item)
            }
            names.insert(name)
            created.append(destination)
        }
        try throwIfCancelledCleaningUp()
        reportProgress(
            currentName: items.last?.lastPathComponent ?? "",
            completedBytes: totalBytes,
            totalBytes: totalBytes,
            completedItems: items.count,
            totalItems: items.count
        )
        return created
    }

    public func trash(_ items: [URL]) throws -> [TrashRecord] {
        var records: [TrashRecord] = []
        for item in items {
            try context.throwIfCancelled()
            try prepare(item)
            guard fileManager.fileExists(atPath: item.path) else {
                throw missingItem(item)
            }
            var resulting: NSURL?
            do {
                try fileManager.trashItem(at: item, resultingItemURL: &resulting)
            } catch {
                throw Self.mapError(error, url: item)
            }
            records.append(TrashRecord(originalURL: item, trashedURL: resulting as URL?))
        }
        return records
    }

    public func restore(_ records: [TrashRecord]) throws {
        for record in records.reversed() {
            try context.throwIfCancelled()
            try prepare(record.originalURL)
            guard let trashed = record.trashedURL else {
                throw FileOperationError.failed("The item is no longer in the Trash.")
            }
            if fileManager.fileExists(atPath: record.originalURL.path) {
                throw FileOperationError.restoreBlocked(record.originalURL)
            }
            let parent = record.originalURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: parent.path) {
                do {
                    try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
                } catch {
                    throw Self.mapError(error, url: parent)
                }
            }
            do {
                try fileManager.moveItem(at: trashed, to: record.originalURL)
            } catch {
                throw Self.mapError(error, url: record.originalURL)
            }
        }
    }

    public func conflicts(for items: [URL], into destination: URL) throws -> [NameConflict] {
        try prepare(destination)
        try ensureDirectory(destination)
        let names = try existingNames(in: destination)
        var found: [NameConflict] = []
        for item in items {
            if item.deletingLastPathComponent().representsSameLocation(as: destination) {
                continue
            }
            let proposed = destination.appendingPathComponent(item.lastPathComponent)
            if FileNameRules.contains(names, item.lastPathComponent) {
                found.append(NameConflict(source: item, destination: proposed, existingName: item.lastPathComponent))
            }
        }
        return found
    }

    /// Moves or copies `items` into `destination`. A name clash never overwrites
    /// unless `resolveConflict` returns `.replace`. `.stop` leaves later items alone.
    public func transfer(
        _ items: [URL],
        into destination: URL,
        mode: TransferMode,
        resolveConflict: (NameConflict) -> ConflictResolution
    ) throws -> TransferOutcome {
        createdDestinations.removeAll()
        pendingReplaced = nil
        try prepare(destination)
        try ensureDirectory(destination)
        var completed: [TransferItemResult] = []
        var names = try existingNames(in: destination)
        let totalBytes = items.reduce(Int64(0)) { $0 + byteSize(of: $1) }
        var completedBytes: Int64 = 0

        for (index, item) in items.enumerated() {
            try throwIfCancelledCleaningUp()
            try prepare(item)
            guard fileManager.fileExists(atPath: item.path) else {
                throw missingItem(item)
            }
            if isDirectory(item), PathCoverage.covers(root: item, candidate: destination) {
                throw FileOperationError.cannotMoveIntoItself(item)
            }

            let sameFolder = item.deletingLastPathComponent().representsSameLocation(as: destination)
            if sameFolder, mode == .move {
                continue
            }

            let isDirectory = isDirectory(item)
            var targetName = item.lastPathComponent
            var replaced: TrashRecord?
            let effectiveMode: TransferMode = sameFolder ? .copy : mode

            if sameFolder {
                targetName = FileNameRules.duplicateName(
                    for: item.lastPathComponent,
                    isDirectory: isDirectory,
                    existing: names
                )
            } else if FileNameRules.contains(names, targetName) {
                let conflict = NameConflict(
                    source: item,
                    destination: destination.appendingPathComponent(targetName),
                    existingName: targetName
                )
                switch resolveConflict(conflict) {
                case .stop:
                    return TransferOutcome(completed: completed, stopped: true)
                case .keepBoth:
                    targetName = FileNameRules.keepBothName(
                        for: item.lastPathComponent,
                        isDirectory: isDirectory,
                        existing: names
                    )
                case .replace:
                    let existing = destination.appendingPathComponent(targetName)
                    replaced = try trash([existing]).first
                    pendingReplaced = replaced
                    names = try existingNames(in: destination)
                }
            }

            let target = destination.appendingPathComponent(targetName, isDirectory: isDirectory)
            if fileManager.fileExists(atPath: target.path) {
                restorePendingReplace()
                throw FileOperationError.failed("“\(targetName)” already exists. Wayfinder will not overwrite it.")
            }

            reportProgress(
                currentName: item.lastPathComponent,
                completedBytes: completedBytes,
                totalBytes: totalBytes,
                completedItems: index,
                totalItems: items.count
            )

            rememberCreated(source: item, destination: target)
            do {
                switch effectiveMode {
                case .copy:
                    try copyItem(
                        at: item,
                        to: target,
                        completedBytes: &completedBytes,
                        totalBytes: totalBytes,
                        completedItems: index,
                        totalItems: items.count
                    )
                case .move:
                    try moveVerified(
                        from: item,
                        to: target,
                        completedBytes: &completedBytes,
                        totalBytes: totalBytes,
                        completedItems: index,
                        totalItems: items.count
                    )
                }
            } catch {
                cleanupCreatedDestinations()
                restorePendingReplace()
                if let operation = error as? FileOperationError {
                    throw operation
                }
                throw Self.mapError(error, url: item)
            }
            pendingReplaced = nil
            names.insert(targetName)
            completed.append(
                TransferItemResult(source: item, destination: target, mode: effectiveMode, replaced: replaced)
            )
        }
        try throwIfCancelledCleaningUp()
        reportProgress(
            currentName: items.last?.lastPathComponent ?? "",
            completedBytes: totalBytes,
            totalBytes: totalBytes,
            completedItems: items.count,
            totalItems: items.count
        )
        return TransferOutcome(completed: completed, stopped: false)
    }

    public func removeCreated(_ urls: [URL]) throws {
        for url in urls {
            try context.throwIfCancelled()
            try prepare(url)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            do {
                try fileManager.removeItem(at: url)
            } catch {
                throw Self.mapError(error, url: url)
            }
        }
    }

    public func undoTransfer(_ results: [TransferItemResult]) throws {
        for result in results.reversed() {
            try context.throwIfCancelled()
            try prepare(result.destination)
            switch result.mode {
            case .copy:
                if fileManager.fileExists(atPath: result.destination.path) {
                    do {
                        try fileManager.removeItem(at: result.destination)
                    } catch {
                        throw Self.mapError(error, url: result.destination)
                    }
                }
            case .move:
                if fileManager.fileExists(atPath: result.destination.path) {
                    let parent = result.source.deletingLastPathComponent()
                    if !fileManager.fileExists(atPath: parent.path) {
                        do {
                            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
                        } catch {
                            throw Self.mapError(error, url: parent)
                        }
                    }
                    if fileManager.fileExists(atPath: result.source.path) {
                        throw FileOperationError.restoreBlocked(result.source)
                    }
                    var completedBytes: Int64 = 0
                    try moveVerified(
                        from: result.destination,
                        to: result.source,
                        completedBytes: &completedBytes,
                        totalBytes: byteSize(of: result.destination),
                        completedItems: 0,
                        totalItems: 1
                    )
                }
            }
            if let replaced = result.replaced {
                try restore([replaced])
            }
        }
    }

    private func rememberCreated(source: URL, destination: URL) {
        createdDestinations.append((source, destination))
    }

    /// Removes destination items this operation created when the source is still
    /// there. A finished same-volume move has already taken the source away, so
    /// that destination stays. Pre-existing files are never recorded here.
    private func cleanupCreatedDestinations() {
        for pair in createdDestinations.reversed() {
            guard fileManager.fileExists(atPath: pair.source.path) else { continue }
            guard fileManager.fileExists(atPath: pair.destination.path) else { continue }
            try? fileManager.removeItem(at: pair.destination)
        }
        createdDestinations.removeAll()
    }

    /// Puts a Replace victim back after the partial destination is gone.
    /// Restore ignores the cancelled flag so a stopped transfer still puts
    /// the original item back.
    private func restorePendingReplace() {
        guard let record = pendingReplaced else { return }
        pendingReplaced = nil
        let previous = context
        context = FileOperationContext()
        try? restore([record])
        context = previous
    }

    private func throwIfCancelledCleaningUp() throws {
        if context.cancellation.isCancelled {
            cleanupCreatedDestinations()
            restorePendingReplace()
            throw FileOperationError.cancelled
        }
    }

    private func prepare(_ url: URL) throws {
        FileOperationThreadGuard.check(operation: "FileOperations")
        try throwIfCancelledCleaningUp()
        if VolumePath.isExternal(url), let root = VolumePath.externalRoot(forPath: url.standardizedFileURL.path),
           !fileManager.fileExists(atPath: root) {
            throw FileOperationError.volumeGone(url)
        }
    }

    private func missingItem(_ url: URL) -> FileOperationError {
        if VolumePath.isExternal(url) {
            return .volumeGone(url)
        }
        return .notFound(url)
    }

    private func ensureDirectory(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            if VolumePath.isExternal(url), !fileManager.fileExists(atPath: url.path) {
                throw FileOperationError.volumeGone(url)
            }
            throw FileOperationError.destinationNotFolder(url)
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        _ = fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return isDirectory.boolValue
    }

    /// Same-volume moves rename. Cross-volume moves copy, verify the copy, then
    /// delete the source. A failed verify removes the incomplete copy and keeps
    /// the original.
    private func moveVerified(
        from source: URL,
        to destination: URL,
        completedBytes: inout Int64,
        totalBytes: Int64,
        completedItems: Int,
        totalItems: Int
    ) throws {
        let destinationVolumeURL = destination.deletingLastPathComponent()
        if !requiresCopyThenDelete(from: source, to: destinationVolumeURL) {
            do {
                try fileManager.moveItem(at: source, to: destination)
            } catch {
                throw Self.mapError(error, url: source)
            }
            completedBytes += byteSize(of: destination)
            return
        }

        do {
            try copyItem(
                at: source,
                to: destination,
                completedBytes: &completedBytes,
                totalBytes: totalBytes,
                completedItems: completedItems,
                totalItems: totalItems
            )
        } catch {
            try? fileManager.removeItem(at: destination)
            throw Self.mapError(error, url: source)
        }

        do {
            try verifyCopy(from: source, to: destination)
        } catch {
            try? fileManager.removeItem(at: destination)
            if let operation = error as? FileOperationError {
                throw operation
            }
            throw FileOperationError.copyVerificationFailed(source)
        }

        do {
            try fileManager.removeItem(at: source)
        } catch {
            throw FileOperationError.failed(
                "Copied “\(source.lastPathComponent)”, but couldn’t remove the original: \(error.localizedDescription)"
            )
        }
    }

    private func copyItem(
        at source: URL,
        to destination: URL,
        completedBytes: inout Int64,
        totalBytes: Int64,
        completedItems: Int,
        totalItems: Int
    ) throws {
        try throwIfCancelledCleaningUp()
        FileOperationThreadGuard.check(operation: "copyItem")
        if isSymbolicLink(source) {
            let target = try fileManager.destinationOfSymbolicLink(atPath: source.path)
            try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: target)
            completedBytes += 1
            reportProgress(
                currentName: source.lastPathComponent,
                completedBytes: completedBytes,
                totalBytes: totalBytes,
                completedItems: completedItems,
                totalItems: totalItems
            )
            return
        }
        if isDirectory(source) {
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: false)
            try copyAttributes(from: source, to: destination)
            let children = try fileManager.contentsOfDirectory(
                at: source,
                includingPropertiesForKeys: nil,
                options: []
            )
            for child in children {
                try copyItem(
                    at: child,
                    to: destination.appendingPathComponent(child.lastPathComponent),
                    completedBytes: &completedBytes,
                    totalBytes: totalBytes,
                    completedItems: completedItems,
                    totalItems: totalItems
                )
            }
            return
        }
        try copyFileInChunks(
            from: source,
            to: destination,
            completedBytes: &completedBytes,
            totalBytes: totalBytes,
            completedItems: completedItems,
            totalItems: totalItems
        )
    }

    private func copyFileInChunks(
        from source: URL,
        to destination: URL,
        completedBytes: inout Int64,
        totalBytes: Int64,
        completedItems: Int,
        totalItems: Int
    ) throws {
        guard fileManager.createFile(atPath: destination.path, contents: nil) else {
            throw FileOperationError.failed("Couldn’t create “\(destination.lastPathComponent)”.")
        }
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        let writer = try FileHandle(forWritingTo: destination)
        defer { try? writer.close() }
        while true {
            try throwIfCancelledCleaningUp()
            if copyChunkDelay > 0 {
                Thread.sleep(forTimeInterval: copyChunkDelay)
                try throwIfCancelledCleaningUp()
            }
            let chunk = reader.readData(ofLength: 256 * 1024)
            if chunk.isEmpty { break }
            writer.write(chunk)
            completedBytes += Int64(chunk.count)
            reportProgress(
                currentName: source.lastPathComponent,
                completedBytes: completedBytes,
                totalBytes: max(totalBytes, completedBytes),
                completedItems: completedItems,
                totalItems: totalItems
            )
        }
        try copyAttributes(from: source, to: destination)
    }

    private func copyAttributes(from source: URL, to destination: URL) throws {
        let attributes = try fileManager.attributesOfItem(atPath: source.path)
        var copied: [FileAttributeKey: Any] = [:]
        if let permissions = attributes[.posixPermissions] {
            copied[.posixPermissions] = permissions
        }
        if let modified = attributes[.modificationDate] {
            copied[.modificationDate] = modified
        }
        if !copied.isEmpty {
            try fileManager.setAttributes(copied, ofItemAtPath: destination.path)
        }
    }

    private func byteSize(of url: URL) -> Int64 {
        if isSymbolicLink(url) { return 1 }
        if isDirectory(url) {
            guard let children = try? fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: []
            ) else {
                return 0
            }
            return children.reduce(Int64(0)) { $0 + byteSize(of: $1) }
        }
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return 0
        }
        return size.int64Value
    }

    private func reportProgress(
        currentName: String,
        completedBytes: Int64,
        totalBytes: Int64,
        completedItems: Int,
        totalItems: Int
    ) {
        context.report(
            FileOperationProgress(
                verb: context.verb,
                currentName: currentName,
                completedBytes: completedBytes,
                totalBytes: totalBytes,
                completedItems: completedItems,
                totalItems: totalItems
            )
        )
    }

    private func verifyCopy(from source: URL, to destination: URL) throws {
        if let copyVerifier {
            try copyVerifier(source, destination)
            return
        }
        guard copiesMatch(source, destination) else {
            throw FileOperationError.copyVerificationFailed(source)
        }
    }

    /// Confirms the destination is a faithful copy before a cross-volume delete.
    public func copiesMatch(_ source: URL, _ destination: URL) -> Bool {
        guard itemExists(source), itemExists(destination) else { return false }
        let sourceLink = isSymbolicLink(source)
        let destinationLink = isSymbolicLink(destination)
        if sourceLink || destinationLink {
            guard sourceLink, destinationLink else { return false }
            let sourceTarget = try? fileManager.destinationOfSymbolicLink(atPath: source.path)
            let destinationTarget = try? fileManager.destinationOfSymbolicLink(atPath: destination.path)
            return sourceTarget == destinationTarget
        }
        let sourceDirectory = isDirectory(source)
        let destinationDirectory = isDirectory(destination)
        if sourceDirectory || destinationDirectory {
            guard sourceDirectory, destinationDirectory else { return false }
            return directoryContentsMatch(source, destination)
        }
        return fileContentsMatch(source, destination)
    }

    private func directoryContentsMatch(_ source: URL, _ destination: URL) -> Bool {
        guard let sourceNames = try? existingNames(in: source),
              let destinationNames = try? existingNames(in: destination) else {
            return false
        }
        let sourceSorted = sourceNames.sorted()
        let destinationSorted = destinationNames.sorted()
        guard sourceSorted.count == destinationSorted.count else { return false }
        for (left, right) in zip(sourceSorted, destinationSorted) {
            if left.compare(right, options: [.caseInsensitive, .literal]) != .orderedSame {
                return false
            }
            let sourceChild = source.appendingPathComponent(left)
            let destinationChild = destination.appendingPathComponent(right)
            if !copiesMatch(sourceChild, destinationChild) {
                return false
            }
        }
        return true
    }

    private func fileContentsMatch(_ source: URL, _ destination: URL) -> Bool {
        guard let sourceSize = fileSize(source), let destinationSize = fileSize(destination), sourceSize == destinationSize else {
            return false
        }
        guard let sourceHandle = try? FileHandle(forReadingFrom: source) else { return false }
        defer { try? sourceHandle.close() }
        guard let destinationHandle = try? FileHandle(forReadingFrom: destination) else { return false }
        defer { try? destinationHandle.close() }
        while true {
            let sourceChunk = sourceHandle.readData(ofLength: 64 * 1024)
            let destinationChunk = destinationHandle.readData(ofLength: 64 * 1024)
            if sourceChunk != destinationChunk {
                return false
            }
            if sourceChunk.isEmpty {
                return true
            }
        }
    }

    private func fileSize(_ url: URL) -> UInt64? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else {
            return nil
        }
        return size.uint64Value
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func itemExists(_ url: URL) -> Bool {
        if isSymbolicLink(url) { return true }
        return fileManager.fileExists(atPath: url.path)
    }
}
