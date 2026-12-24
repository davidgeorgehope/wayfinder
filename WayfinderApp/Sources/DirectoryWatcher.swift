import CoreServices
import Foundation
import WayfinderCore

/// FSEvents for local folders, with a short poll on network volumes.
final class DirectoryWatcher {
    private var stream: FSEventStreamRef?
    private var pollTimer: Timer?
    private var debounceTimer: Timer?
    private var onChange: (() -> Void)?

    func watch(_ url: URL, onChange: @escaping () -> Void) {
        stop()
        self.onChange = onChange
        // `/Volumes/…` is polled. Stating `volumeIsLocal` on the main thread can
        // freeze the window when a share is wedged. Local folders still use FSEvents.
        let isExternal = VolumePath.isExternal(url)
        if !isExternal, startStream(at: url) {
            return
        }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.scheduleFire()
        }
    }

    func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        debounceTimer?.invalidate()
        debounceTimer = nil
        pollTimer?.invalidate()
        pollTimer = nil
        onChange = nil
    }

    deinit {
        stop()
    }

    fileprivate func scheduleFire() {
        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
            self?.onChange?()
        }
    }

    private func startStream(at url: URL) -> Bool {
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        guard let created = FSEventStreamCreate(
            nil,
            wayfinderFSEventsCallback,
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.3,
            flags
        ) else {
            return false
        }
        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        return true
    }
}

private func wayfinderFSEventsCallback(
    _ stream: ConstFSEventStreamRef,
    _ info: UnsafeMutableRawPointer?,
    _ numEvents: Int,
    _ eventPaths: UnsafeMutableRawPointer,
    _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIds: UnsafePointer<FSEventStreamEventId>
) {
    guard let info else { return }
    Unmanaged<DirectoryWatcher>.fromOpaque(info).takeUnretainedValue().scheduleFire()
}
