import Foundation

/// Runs filesystem calls off the main thread, isolated by volume.
///
/// Each volume gets its own concurrent queue so a hung SMB `readdir` cannot
/// stall listings on another disk, and cannot occupy the main thread. A timeout
/// or cancel resumes the waiter even while the kernel call is still blocked.
public final class FileIOExecutor: @unchecked Sendable {
    public static let shared = FileIOExecutor()

    private let lock = NSLock()
    private var queues: [String: DispatchQueue] = [:]
    private let timeoutQueue = DispatchQueue(label: "app.wayfinder.io.timeout", qos: .userInitiated)

    public init() {}

    public func queue(forVolumeKey key: String) -> DispatchQueue {
        lock.lock()
        defer { lock.unlock() }
        if let existing = queues[key] {
            return existing
        }
        let created = DispatchQueue(
            label: "app.wayfinder.io.\(key)",
            qos: .userInitiated,
            attributes: .concurrent
        )
        queues[key] = created
        return created
    }

    /// Runs `work` on the volume queue. The calling thread is never used for `work`.
    public func perform<T>(
        volumeKey: String,
        timeout: TimeInterval?,
        cancellation: IOCancellation,
        abandonOnCancel: Bool = true,
        work: @escaping () throws -> T
    ) async throws -> T {
        try cancellation.throwIfCancelled()
        return try await withCheckedThrowingContinuation { continuation in
            let finish = FinishOnce<T>(continuation)
            if abandonOnCancel {
                cancellation.onCancel {
                    finish.resume(throwing: FileIOError.cancelled)
                }
            }
            if let timeout, timeout > 0 {
                timeoutQueue.asyncAfter(deadline: .now() + timeout) {
                    finish.resume(throwing: FileIOError.timedOut)
                }
            }
            queue(forVolumeKey: volumeKey).async {
                if cancellation.isCancelled {
                    finish.resume(throwing: FileIOError.cancelled)
                    return
                }
                do {
                    let value = try work()
                    if cancellation.isCancelled {
                        finish.resume(throwing: FileIOError.cancelled)
                    } else {
                        finish.resume(returning: value)
                    }
                } catch {
                    finish.resume(throwing: error)
                }
            }
        }
    }

    public func perform<T>(
        at url: URL,
        policy: IOTimeoutPolicy = .standard,
        cancellation: IOCancellation,
        work: @escaping () throws -> T
    ) async throws -> T {
        do {
            return try await perform(
                volumeKey: VolumePath.isolationKey(for: url),
                timeout: policy.timeout(for: url),
                cancellation: cancellation,
                work: work
            )
        } catch FileIOError.timedOut {
            throw FileIOError.unresponsive(url)
        }
    }
}

private final class FinishOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        take()?.resume(returning: value)
    }

    func resume(throwing error: Error) {
        take()?.resume(throwing: error)
    }

    private func take() -> CheckedContinuation<T, Error>? {
        lock.lock()
        defer { lock.unlock() }
        let current = continuation
        continuation = nil
        return current
    }
}
