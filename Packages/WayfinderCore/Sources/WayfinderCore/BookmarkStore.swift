import Foundation

public protocol BookmarkPersistence: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    func allKeys() -> [String]
}

public final class InMemoryBookmarkPersistence: BookmarkPersistence {
    private var storage: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func data(forKey key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        if let data {
            storage[key] = data
        } else {
            storage.removeValue(forKey: key)
        }
    }

    public func allKeys() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(storage.keys)
    }
}

/// Bookmark blobs live in the app's own support directory, never in the folders being browsed.
public final class FileBookmarkPersistence: BookmarkPersistence {
    private let fileURL: URL
    private var storage: [String: Data]
    private let lock = NSLock()

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? PropertyListDecoder().decode([String: Data].self, from: data) {
            storage = decoded
        } else {
            storage = [:]
        }
    }

    public static func defaultFileURL(fileManager: FileManager = .default) throws -> URL {
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = support.appendingPathComponent("Wayfinder", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("bookmarks.plist")
    }

    public func data(forKey key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.lock()
        if let data {
            storage[key] = data
        } else {
            storage.removeValue(forKey: key)
        }
        let snapshot = storage
        lock.unlock()
        persist(snapshot)
    }

    public func allKeys() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(storage.keys)
    }

    private func persist(_ snapshot: [String: Data]) {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try PropertyListEncoder().encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // The in-memory copy still works for this launch. The next grant retries the write.
        }
    }
}
