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
        case .failed(let detail):
            return detail
        }
    }
}

/// Filesystem mutations used by the list, the sunburst, and unit tests.
/// Never overwrites a destination unless the caller chose Replace.
public final class FileOperations {
    public typealias VolumeIdentifier = (URL) -> String?
    public typealias CopyVerifier = (URL, URL) throws -> Void

    private let fileManager: FileManager
    private let volumeIdentifier: VolumeIdentifier
    private let copyVerifier: CopyVerifier?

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
        let urls = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: []
        )
        return Set(urls.map(\.lastPathComponent))
    }

    public func createUntitledFolder(in directory: URL) throws -> URL {
        try ensureDirectory(directory)
        let name = FileNameRules.untitledFolderName(existing: try existingNames(in: directory))
        let url = directory.appendingPathComponent(name, isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    public func rename(_ item: URL, to newName: String) throws -> URL {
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
            throw FileOperationError.notFound(item)
        }
        do {
            try fileManager.moveItem(at: item, to: destination)
        } catch {
            throw FileOperationError.failed(error.localizedDescription)
        }
        return destination
    }

    public func duplicate(_ items: [URL]) throws -> [URL] {
        var created: [URL] = []
        for item in items {
            guard fileManager.fileExists(atPath: item.path) else {
                throw FileOperationError.notFound(item)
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
            do {
                try fileManager.copyItem(at: item, to: destination)
            } catch {
                throw FileOperationError.failed(error.localizedDescription)
            }
            names.insert(name)
            created.append(destination)
        }
        return created
    }

    public func trash(_ items: [URL]) throws -> [TrashRecord] {
        var records: [TrashRecord] = []
        for item in items {
            guard fileManager.fileExists(atPath: item.path) else {
                throw FileOperationError.notFound(item)
            }
            var resulting: NSURL?
            do {
                try fileManager.trashItem(at: item, resultingItemURL: &resulting)
            } catch {
                throw FileOperationError.failed(error.localizedDescription)
            }
            records.append(TrashRecord(originalURL: item, trashedURL: resulting as URL?))
        }
        return records
    }

    public func restore(_ records: [TrashRecord]) throws {
        for record in records.reversed() {
            guard let trashed = record.trashedURL else {
                throw FileOperationError.failed("The item is no longer in the Trash.")
            }
            if fileManager.fileExists(atPath: record.originalURL.path) {
                throw FileOperationError.restoreBlocked(record.originalURL)
            }
            let parent = record.originalURL.deletingLastPathComponent()
            if !fileManager.fileExists(atPath: parent.path) {
                try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            do {
                try fileManager.moveItem(at: trashed, to: record.originalURL)
            } catch {
                throw FileOperationError.failed(error.localizedDescription)
            }
        }
    }

    public func conflicts(for items: [URL], into destination: URL) throws -> [NameConflict] {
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
        try ensureDirectory(destination)
        var completed: [TransferItemResult] = []
        var names = try existingNames(in: destination)

        for item in items {
            guard fileManager.fileExists(atPath: item.path) else {
                throw FileOperationError.notFound(item)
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
                    names = try existingNames(in: destination)
                }
            }

            let target = destination.appendingPathComponent(targetName, isDirectory: isDirectory)
            if fileManager.fileExists(atPath: target.path) {
                throw FileOperationError.failed("“\(targetName)” already exists. Wayfinder will not overwrite it.")
            }

            do {
                switch effectiveMode {
                case .copy:
                    try fileManager.copyItem(at: item, to: target)
                case .move:
                    try moveVerified(from: item, to: target)
                }
            } catch let error as FileOperationError {
                throw error
            } catch {
                throw FileOperationError.failed(error.localizedDescription)
            }
            names.insert(targetName)
            completed.append(
                TransferItemResult(source: item, destination: target, mode: effectiveMode, replaced: replaced)
            )
        }
        return TransferOutcome(completed: completed, stopped: false)
    }

    public func removeCreated(_ urls: [URL]) throws {
        for url in urls {
            guard fileManager.fileExists(atPath: url.path) else { continue }
            do {
                try fileManager.removeItem(at: url)
            } catch {
                throw FileOperationError.failed(error.localizedDescription)
            }
        }
    }

    public func undoTransfer(_ results: [TransferItemResult]) throws {
        for result in results.reversed() {
            switch result.mode {
            case .copy:
                if fileManager.fileExists(atPath: result.destination.path) {
                    try fileManager.removeItem(at: result.destination)
                }
            case .move:
                if fileManager.fileExists(atPath: result.destination.path) {
                    let parent = result.source.deletingLastPathComponent()
                    if !fileManager.fileExists(atPath: parent.path) {
                        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
                    }
                    if fileManager.fileExists(atPath: result.source.path) {
                        throw FileOperationError.restoreBlocked(result.source)
                    }
                    try moveVerified(from: result.destination, to: result.source)
                }
            }
            if let replaced = result.replaced {
                try restore([replaced])
            }
        }
    }

    private func ensureDirectory(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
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
    private func moveVerified(from source: URL, to destination: URL) throws {
        let destinationVolumeURL = destination.deletingLastPathComponent()
        if !requiresCopyThenDelete(from: source, to: destinationVolumeURL) {
            do {
                try fileManager.moveItem(at: source, to: destination)
            } catch {
                throw FileOperationError.failed(error.localizedDescription)
            }
            return
        }

        do {
            try fileManager.copyItem(at: source, to: destination)
        } catch {
            throw FileOperationError.failed(error.localizedDescription)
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
