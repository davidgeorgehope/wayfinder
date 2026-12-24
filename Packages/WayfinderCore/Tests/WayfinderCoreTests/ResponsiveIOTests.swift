import XCTest
@testable import WayfinderCore

private struct SlowDirectoryReader: DirectoryReading {
    var delay: TimeInterval
    var items: [DirectoryItem]
    var started: (@Sendable () -> Void)?

    func readDirectory(
        at url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) throws -> [DirectoryItem] {
        started?()
        let deadline = Date().addingTimeInterval(delay)
        while Date() < deadline {
            try cancellation.throwIfCancelled()
            Thread.sleep(forTimeInterval: 0.02)
        }
        try cancellation.throwIfCancelled()
        return items
    }
}

private struct HangingDirectoryReader: DirectoryReading {
    var started: DispatchSemaphore
    var release: DispatchSemaphore

    func readDirectory(
        at url: URL,
        includingHidden: Bool,
        cancellation: IOCancellation
    ) throws -> [DirectoryItem] {
        started.signal()
        release.wait()
        try cancellation.throwIfCancelled()
        return []
    }
}

private struct SlowThumbnailProvider: ThumbnailProviding {
    var delay: TimeInterval

    func thumbnail(for url: URL, cancellation: IOCancellation) throws -> String {
        let deadline = Date().addingTimeInterval(delay)
        while Date() < deadline {
            try cancellation.throwIfCancelled()
            Thread.sleep(forTimeInterval: 0.02)
        }
        return url.lastPathComponent
    }
}

final class ResponsiveIOTests: XCTestCase {
    func testSlowListingCanBeCancelled() async throws {
        let started = DispatchSemaphore(value: 0)
        let reader = SlowDirectoryReader(
            delay: 4,
            items: [DirectoryItem(url: URL(fileURLWithPath: "/tmp/a"), name: "a", isDirectory: false, kind: "Document")],
            started: { started.signal() }
        )
        let listing = ResponsiveDirectoryListing(
            reader: reader,
            policy: IOTimeoutPolicy(externalTimeout: 8, localTimeout: 8)
        )
        let cancellation = IOCancellation()
        let finished = expectation(description: "listing ends")
        var caught: Error?
        Task {
            do {
                _ = try await listing.load(
                    url: URL(fileURLWithPath: "/tmp/wayfinder-slow-list"),
                    includingHidden: true,
                    cancellation: cancellation
                )
            } catch {
                caught = error
            }
            finished.fulfill()
        }
        XCTAssertEqual(started.wait(timeout: .now() + 2), .success)
        cancellation.cancel()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(caught as? FileIOError, .cancelled)
    }

    func testHungListingTimesOutAsUnresponsive() async throws {
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let reader = HangingDirectoryReader(started: started, release: release)
        let listing = ResponsiveDirectoryListing(
            reader: reader,
            policy: IOTimeoutPolicy(externalTimeout: 0.3, localTimeout: 0.3)
        )
        let began = CFAbsoluteTimeGetCurrent()
        do {
            _ = try await listing.load(
                url: URL(fileURLWithPath: "/Volumes/SimShare/Projects"),
                includingHidden: true
            )
            XCTFail("hung listing should time out")
        } catch let error as FileIOError {
            switch error {
            case .unresponsive, .timedOut:
                break
            default:
                XCTFail("unexpected \(error)")
            }
        }
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - began, 2)
        XCTAssertEqual(started.wait(timeout: .now() + 1), .success)
    }

    func testSlowListingDoesNotBlockTheCallerThread() async throws {
        let reader = SlowDirectoryReader(
            delay: 0.8,
            items: [],
            started: nil
        )
        let listing = ResponsiveDirectoryListing(
            reader: reader,
            policy: IOTimeoutPolicy(externalTimeout: 3, localTimeout: 3)
        )
        let caller = DispatchQueue(label: "wayfinder.test.caller")
        let callerStayedFree = expectation(description: "caller handled other work")
        let listingDone = expectation(description: "listing finished")

        caller.async {
            Task {
                _ = try? await listing.load(
                    url: URL(fileURLWithPath: "/tmp/wayfinder-slow-list"),
                    includingHidden: true
                )
                listingDone.fulfill()
            }
            caller.async {
                callerStayedFree.fulfill()
            }
        }

        await fulfillment(of: [callerStayedFree], timeout: 0.4)
        await fulfillment(of: [listingDone], timeout: 3)
    }

    func testSlowThumbnailCanBeCancelled() async throws {
        let loader = ThumbnailLoader(
            provider: SlowThumbnailProvider(delay: 4),
            policy: IOTimeoutPolicy(externalTimeout: 8, localTimeout: 8)
        )
        let cancellation = IOCancellation()
        let finished = expectation(description: "thumbnail ends")
        var caught: Error?
        Task {
            do {
                _ = try await loader.load(
                    url: URL(fileURLWithPath: "/tmp/photo.jpg"),
                    cancellation: cancellation
                )
            } catch {
                caught = error
            }
            finished.fulfill()
        }
        try await Task.sleep(nanoseconds: 80_000_000)
        cancellation.cancel()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(caught as? FileIOError, .cancelled)
    }

    func testHungThumbnailTimesOut() async throws {
        struct Hang: ThumbnailProviding {
            func thumbnail(for url: URL, cancellation: IOCancellation) throws -> String {
                Thread.sleep(forTimeInterval: 5)
                return "late"
            }
        }
        let loader = ThumbnailLoader(
            provider: Hang(),
            policy: IOTimeoutPolicy(externalTimeout: 0.25, localTimeout: 0.25)
        )
        do {
            _ = try await loader.load(url: URL(fileURLWithPath: "/Volumes/SimShare/photo.jpg"))
            XCTFail("hung thumbnail should time out")
        } catch let error as FileIOError {
            switch error {
            case .unresponsive, .timedOut:
                break
            default:
                XCTFail("unexpected \(error)")
            }
        }
    }

    func testExecutorTimeoutDoesNotWaitForHungWork() async throws {
        let executor = FileIOExecutor()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let began = CFAbsoluteTimeGetCurrent()
        do {
            _ = try await executor.perform(
                volumeKey: "/Volumes/SimShare",
                timeout: 0.25,
                cancellation: IOCancellation()
            ) {
                release.wait()
                return 1
            }
            XCTFail("expected timeout")
        } catch FileIOError.timedOut {
            // Expected. The worker is still blocked until `release`.
        }
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - began, 1.5)
    }

    func testOtherVolumeWorkRunsWhileOneVolumeIsHung() async throws {
        let executor = FileIOExecutor()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let hungStarted = DispatchSemaphore(value: 0)
        Task {
            _ = try? await executor.perform(
                volumeKey: "/Volumes/Hung",
                timeout: 4,
                cancellation: IOCancellation()
            ) {
                hungStarted.signal()
                release.wait()
                return 0
            }
        }
        XCTAssertEqual(hungStarted.wait(timeout: .now() + 1), .success)
        let value = try await executor.perform(
            volumeKey: "/",
            timeout: 1,
            cancellation: IOCancellation()
        ) {
            42
        }
        XCTAssertEqual(value, 42)
    }
}

final class VolumeReconnectTests: XCTestCase {
    func testCaptureIgnoresBootVolumeFolders() {
        XCTAssertNil(RememberedVolumeLocation.capture(folder: URL(fileURLWithPath: "/Users/me/Documents")))
    }

    func testRemountRestoresRelativeFolder() {
        let remembered = RememberedVolumeLocation.capture(
            folder: URL(fileURLWithPath: "/Volumes/Archive/Photos/2024")
        )
        let location = try! XCTUnwrap(remembered)
        XCTAssertEqual(location.relativePath, "/Photos/2024")
        let restored = VolumeReconnect.restoredFolder(
            remembered: location,
            remountedRoot: URL(fileURLWithPath: "/Volumes/Archive 1")
        )
        XCTAssertEqual(restored.path, "/Volumes/Archive 1/Photos/2024")
    }

    func testRemountMatchesRenamedMountPoint() {
        let remembered = RememberedVolumeLocation(
            volumeRootPath: "/Volumes/Archive",
            folderPath: "/Volumes/Archive/Photos",
            relativePath: "/Photos"
        )
        XCTAssertTrue(VolumeReconnect.matches(
            remembered: remembered,
            mountedRoot: URL(fileURLWithPath: "/Volumes/Archive 1")
        ))
        XCTAssertFalse(VolumeReconnect.matches(
            remembered: remembered,
            mountedRoot: URL(fileURLWithPath: "/Volumes/Other")
        ))
    }

    func testExternalTimeoutIsShorterThanLocal() {
        let policy = IOTimeoutPolicy.standard
        XCTAssertEqual(policy.timeout(for: URL(fileURLWithPath: "/Volumes/NAS/Share")), 3)
        XCTAssertEqual(policy.timeout(for: URL(fileURLWithPath: "/Users/me/Documents")), 12)
        XCTAssertTrue(VolumePath.isExternal(URL(fileURLWithPath: "/Volumes/USB/DCIM")))
        XCTAssertFalse(VolumePath.isExternal(URL(fileURLWithPath: "/Users/me")))
    }
}
