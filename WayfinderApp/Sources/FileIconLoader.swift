import AppKit
import UniformTypeIdentifiers
import WayfinderCore

/// Loads file icons off the main thread so a slow share cannot freeze the list.
final class FileIconLoader: @unchecked Sendable {
    static let shared = FileIconLoader()

    private let executor = FileIOExecutor.shared
    private let lock = NSLock()
    private var cache: [String: NSImage] = [:]

    func placeholder(isDirectory: Bool) -> NSImage {
        let type: UTType = isDirectory ? .folder : .data
        let image = NSWorkspace.shared.icon(for: type)
        image.size = NSSize(width: 20, height: 20)
        return image
    }

    func cachedIcon(for url: URL) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        return cache[url.path]
    }

    func load(url: URL, cancellation: IOCancellation) async -> NSImage? {
        if let cached = cachedIcon(for: url) { return cached }
        if cancellation.isCancelled { return nil }
        let path = url.path
        do {
            let image: NSImage = try await executor.perform(
                at: url,
                cancellation: cancellation
            ) {
                try cancellation.throwIfCancelled()
                let icon = NSWorkspace.shared.icon(forFile: path)
                icon.size = NSSize(width: 20, height: 20)
                return icon
            }
            store(image, for: path)
            return image
        } catch {
            return nil
        }
    }

    func cancelAll(except cancellation: IOCancellation?) {
        _ = cancellation
    }

    private func store(_ image: NSImage, for path: String) {
        lock.lock()
        cache[path] = image
        if cache.count > 400 {
            cache.removeValue(forKey: cache.keys.first ?? path)
        }
        lock.unlock()
    }
}
