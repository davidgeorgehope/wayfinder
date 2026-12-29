import Foundation

/// Debug guard: FileManager mutations must not run on the main thread.
///
/// The shipping app turns `enforceOffMainThread` on at launch. Unit tests that
/// call `FileOperations` directly leave it off. `ResponsiveFileOperations` also
/// marks the worker thread so a mistaken main-thread hop still trips the check.
public enum FileOperationThreadGuard {
    private static let workerKey = "wayfinder.fileOperation.backgroundWorker"
    private static let lock = NSLock()
    private static var enforceOffMainThread = false

    public static var isEnforcingOffMainThread: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return enforceOffMainThread
        }
        set {
            lock.lock()
            enforceOffMainThread = newValue
            lock.unlock()
        }
    }

    public static func check(operation: String = "FileManager") {
        #if DEBUG
        let worker = Thread.current.threadDictionary[workerKey] as? Bool ?? false
        if (isEnforcingOffMainThread || worker), Thread.isMainThread {
            assertionFailure("\(operation) ran on the main thread")
        }
        #endif
    }

    public static func withBackgroundWorker<T>(_ body: () throws -> T) rethrows -> T {
        Thread.current.threadDictionary[workerKey] = true
        defer { Thread.current.threadDictionary[workerKey] = false }
        return try body()
    }
}
