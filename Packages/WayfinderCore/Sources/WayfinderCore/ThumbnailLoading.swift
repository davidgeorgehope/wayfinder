import Foundation

/// Cancellable thumbnail (or icon) fetch. The app supplies AppKit loading;
/// tests inject a slow provider.
public protocol ThumbnailProviding: Sendable {
    associatedtype Image: Sendable
    func thumbnail(for url: URL, cancellation: IOCancellation) throws -> Image
}

/// Loads thumbnails on the volume I/O queue with the same cancel and timeout
/// rules as directory listing.
public final class ThumbnailLoader<Provider: ThumbnailProviding>: @unchecked Sendable {
    private let provider: Provider
    private let executor: FileIOExecutor
    private let policy: IOTimeoutPolicy

    public init(
        provider: Provider,
        executor: FileIOExecutor = .shared,
        policy: IOTimeoutPolicy = .standard
    ) {
        self.provider = provider
        self.executor = executor
        self.policy = policy
    }

    public func load(
        url: URL,
        cancellation: IOCancellation = IOCancellation()
    ) async throws -> Provider.Image {
        let provider = self.provider
        return try await executor.perform(
            at: url,
            policy: policy,
            cancellation: cancellation
        ) {
            try cancellation.throwIfCancelled()
            return try provider.thumbnail(for: url, cancellation: cancellation)
        }
    }
}
