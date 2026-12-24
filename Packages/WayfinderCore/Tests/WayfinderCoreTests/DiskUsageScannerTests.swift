import XCTest
@testable import WayfinderCore

final class DiskUsageScannerTests: XCTestCase {
    private var root: URL!
    private let fileManager = FileManager.default

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = fileManager.temporaryDirectory.appendingPathComponent("wayfinder-disk-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? fileManager.removeItem(at: root)
        }
        try super.tearDownWithError()
    }

    func testNestedTreeReportsSizesItemCountsAndNoDSStore() async throws {
        let payloadA = incompressible(4_096, seed: 3)
        let payloadB = incompressible(8_192, seed: 9)
        let payloadC = incompressible(1_024, seed: 5)
        let sub = root.appendingPathComponent("sub", isDirectory: true)
        try fileManager.createDirectory(at: sub, withIntermediateDirectories: true)
        try payloadA.write(to: sub.appendingPathComponent("a.txt"))
        try payloadB.write(to: sub.appendingPathComponent("b.txt"))
        try payloadC.write(to: root.appendingPathComponent("c.txt"))

        let snapshot = await DiskUsageScanner().completeScan(of: root)
        XCTAssertTrue(snapshot.isComplete)
        XCTAssertFalse(snapshot.wasCancelled)
        XCTAssertFalse(snapshot.rootIsMissing)
        let names = try fileManager.contentsOfDirectory(atPath: root.path)
        XCTAssertFalse(names.contains(".DS_Store"))

        let subNode = try XCTUnwrap(snapshot.root.descendant(named: "sub"))
        let a = try XCTUnwrap(subNode.descendant(named: "a.txt"))
        let b = try XCTUnwrap(subNode.descendant(named: "b.txt"))
        let c = try XCTUnwrap(snapshot.root.descendant(named: "c.txt"))
        XCTAssertGreaterThan(a.allocatedSize, 0)
        XCTAssertGreaterThan(b.allocatedSize, 0)
        XCTAssertGreaterThanOrEqual(subNode.allocatedSize, a.allocatedSize + b.allocatedSize)
        XCTAssertGreaterThanOrEqual(snapshot.root.allocatedSize, subNode.allocatedSize + c.allocatedSize)
        XCTAssertEqual(a.itemCount, 1)
        XCTAssertEqual(subNode.itemCount, 2)
        XCTAssertEqual(snapshot.root.itemCount, 4)
        XCTAssertTrue(subNode.children.contains { $0.name == "a.txt" })
    }

    func testResourceValueScanMatchesBulkAccounting() async throws {
        try incompressible(2_048, seed: 2).write(to: root.appendingPathComponent("note.txt"))
        let bulk = await DiskUsageScanner().completeScan(of: root)
        let resource = await DiskUsageScanner(options: DiskUsageScanOptions(useBulkEnumeration: false)).completeScan(of: root)
        let bulkFile = try XCTUnwrap(bulk.root.descendant(named: "note.txt"))
        let resourceFile = try XCTUnwrap(resource.root.descendant(named: "note.txt"))
        XCTAssertGreaterThan(bulkFile.allocatedSize, 0)
        XCTAssertGreaterThan(resourceFile.allocatedSize, 0)
        XCTAssertEqual(bulk.root.itemCount, resource.root.itemCount)
    }

    func testHardLinksAreCountedOnce() async throws {
        let payload = incompressible(256 * 1024, seed: 11)
        let original = root.appendingPathComponent("original.bin")
        let linked = root.appendingPathComponent("sub").appendingPathComponent("linked.bin")
        try fileManager.createDirectory(at: linked.deletingLastPathComponent(), withIntermediateDirectories: true)
        try payload.write(to: original)
        try fileManager.linkItem(at: original, to: linked)

        for bulk in [true, false] {
            let scanner = DiskUsageScanner(options: DiskUsageScanOptions(useBulkEnumeration: bulk))
            let snapshot = await scanner.completeScan(of: root)
            let first = try XCTUnwrap(snapshot.root.descendant(named: "original.bin"))
            let second = try XCTUnwrap(snapshot.root.descendant(named: "linked.bin"))
            XCTAssertEqual(min(first.allocatedSize, second.allocatedSize), 0, "bulk=\(bulk) sizes \(first.allocatedSize), \(second.allocatedSize)")
            XCTAssertGreaterThan(max(first.allocatedSize, second.allocatedSize), 64 * 1024)
            XCTAssertLessThan(snapshot.root.allocatedSize, max(first.allocatedSize, second.allocatedSize) + 256 * 1024)
        }
    }

    func testSymlinksAreNotFollowedIncludingLoops() async throws {
        let outside = fileManager.temporaryDirectory.appendingPathComponent("wayfinder-outside-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: outside) }
        try fileManager.createDirectory(at: outside, withIntermediateDirectories: true)
        try incompressible(200 * 1024, seed: 21).write(to: outside.appendingPathComponent("big.bin"))
        try fileManager.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: outside)
        try fileManager.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)

        let snapshot = await scan(DiskUsageScanner(), root: root, timeout: 4)
        let finished = try XCTUnwrap(snapshot)
        XCTAssertTrue(finished.isComplete)
        XCTAssertFalse(finished.wasCancelled)
        let link = try XCTUnwrap(finished.root.descendant(named: "linked"))
        XCTAssertTrue(link.isSymbolicLink)
        XCTAssertTrue(link.children.isEmpty)
        XCTAssertFalse(link.isDirectory)
        let loop = try XCTUnwrap(finished.root.descendant(named: "loop"))
        XCTAssertTrue(loop.isSymbolicLink)
        XCTAssertTrue(loop.children.isEmpty)
        XCTAssertLessThan(finished.root.allocatedSize, 80 * 1024)
    }

    func testCancellationStopsTheScan() throws {
        for index in 0..<80 {
            try Data([UInt8(index)]).write(to: root.appendingPathComponent("file-\(index).txt"))
        }
        let scanner = DiskUsageScanner(options: DiskUsageScanOptions(
            yieldEntryInterval: 1,
            yieldTimeInterval: 0,
            useBulkEnumeration: true,
            stallTimeout: 0
        ))
        let started = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        scanner.onEntryVisited = { count in
            if count == 6 {
                started.signal()
                gate.wait()
            }
        }
        defer {
            gate.signal()
            scanner.cancel()
        }
        let finished = expectation(description: "scan ends")
        var result: DiskUsageSnapshot?
        Task {
            var latest: DiskUsageSnapshot?
            for await snapshot in scanner.scan(root: root) {
                latest = snapshot
            }
            result = latest
            finished.fulfill()
        }
        XCTAssertEqual(started.wait(timeout: .now() + 5), .success)
        scanner.cancel()
        gate.signal()
        wait(for: [finished], timeout: 5)
        let snapshot = try XCTUnwrap(result)
        XCTAssertTrue(snapshot.wasCancelled)
        XCTAssertFalse(snapshot.isComplete)
        XCTAssertLessThan(snapshot.scannedEntryCount, 80)
        XCTAssertNil(scanner.instantSnapshot(for: root))
    }

    func testUnreadableDirectoriesAreRecorded() async throws {
        try XCTSkipIf(geteuid() == 0, "root ignores directory mode bits")
        let denied = root.appendingPathComponent("NoAccess", isDirectory: true)
        try fileManager.createDirectory(at: denied, withIntermediateDirectories: true)
        try incompressible(32 * 1024, seed: 4).write(to: denied.appendingPathComponent("secret.txt"))
        try fileManager.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        defer { try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: denied.path) }

        let snapshot = await DiskUsageScanner(options: DiskUsageScanOptions(useBulkEnumeration: false)).completeScan(of: root)
        XCTAssertTrue(snapshot.unreadablePaths.contains { $0.lastPathComponent == "NoAccess" })
        XCTAssertGreaterThanOrEqual(snapshot.errorCount, 1)
        let node = try XCTUnwrap(snapshot.root.descendant(named: "NoAccess"))
        XCTAssertTrue(node.unreadable)
        XCTAssertNil(snapshot.root.descendant(named: "secret.txt"))
    }

    func testCompletedScanIsCachedAndCanBeRerooted() async throws {
        let sub = root.appendingPathComponent("sub", isDirectory: true)
        try fileManager.createDirectory(at: sub, withIntermediateDirectories: true)
        try incompressible(3_000, seed: 8).write(to: sub.appendingPathComponent("inside.txt"))
        let scanner = DiskUsageScanner()
        let first = await scanner.completeScan(of: root)
        let cached = try XCTUnwrap(scanner.instantSnapshot(for: root))
        XCTAssertEqual(cached.root.allocatedSize, first.root.allocatedSize)
        let sliced = try XCTUnwrap(scanner.instantSnapshot(for: sub))
        XCTAssertEqual(sliced.root.name, "sub")
        XCTAssertTrue(sliced.isComplete)
        XCTAssertEqual(sliced.root.allocatedSize, first.root.descendant(named: "sub")?.allocatedSize)
        scanner.invalidate(root)
        XCTAssertNil(scanner.instantSnapshot(for: root))
        XCTAssertNil(scanner.instantSnapshot(for: sub))
    }

    func testAPFSClonesAreNotDoubleCounted() async throws {
        let payload = incompressible(256 * 1024, seed: 15)
        let original = root.appendingPathComponent("original.bin")
        let clone = root.appendingPathComponent("clone.bin")
        try payload.write(to: original)
        try XCTSkipUnless(makeClone(from: original, to: clone), "clonefile is not supported on this volume")

        let snapshot = await DiskUsageScanner().completeScan(of: root)
        let first = try XCTUnwrap(snapshot.root.descendant(named: "original.bin"))
        let second = try XCTUnwrap(snapshot.root.descendant(named: "clone.bin"))
        let sum = first.allocatedSize + second.allocatedSize
        XCTAssertGreaterThan(sum, 64 * 1024, "sizes \(first.allocatedSize) + \(second.allocatedSize)")
        XCTAssertLessThan(sum, Int64(payload.count) + Int64(payload.count) / 2, "sizes \(first.allocatedSize) + \(second.allocatedSize)")
    }

    func testStallTimeoutMarksTheScanUnresponsive() throws {
        for index in 0..<12 {
            try Data([UInt8(index)]).write(to: root.appendingPathComponent("file-\(index).txt"))
        }
        let scanner = DiskUsageScanner(options: DiskUsageScanOptions(
            yieldEntryInterval: 1,
            yieldTimeInterval: 0,
            useBulkEnumeration: true,
            stallTimeout: 0.3
        ))
        let started = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        scanner.onEntryVisited = { count in
            if count == 2 {
                started.signal()
                gate.wait()
            }
        }
        defer {
            gate.signal()
            scanner.cancel()
        }
        let finished = expectation(description: "scan times out")
        var result: DiskUsageSnapshot?
        Task {
            var latest: DiskUsageSnapshot?
            for await snapshot in scanner.scan(root: root) {
                latest = snapshot
            }
            result = latest
            finished.fulfill()
        }
        XCTAssertEqual(started.wait(timeout: .now() + 5), .success)
        wait(for: [finished], timeout: 2)
        let snapshot = try XCTUnwrap(result)
        XCTAssertTrue(snapshot.timedOut)
        XCTAssertTrue(snapshot.wasCancelled)
        XCTAssertFalse(snapshot.isComplete)
    }

    func testSlowScanDoesNotBlockTheCallerThread() throws {
        for index in 0..<20 {
            try Data([UInt8(index)]).write(to: root.appendingPathComponent("file-\(index).txt"))
        }
        let scanner = DiskUsageScanner(options: DiskUsageScanOptions(
            yieldEntryInterval: 1,
            yieldTimeInterval: 0,
            stallTimeout: 0
        ))
        let started = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        scanner.onEntryVisited = { count in
            if count == 1 {
                started.signal()
                gate.wait()
            }
        }
        defer {
            gate.signal()
            scanner.cancel()
        }
        let caller = DispatchQueue(label: "wayfinder.test.scan-caller")
        let callerFree = expectation(description: "caller stays free")
        // `scan` cancels when its AsyncStream is released. Keep the stream
        // alive for the rest of the test, matching a real caller that iterates it.
        let hold = ScanStreamHold()
        caller.async {
            hold.stream = scanner.scan(root: self.root)
            caller.async {
                callerFree.fulfill()
            }
        }
        XCTAssertEqual(started.wait(timeout: .now() + 5), .success)
        wait(for: [callerFree], timeout: 0.5)
        gate.signal()
        hold.stream = nil
    }

    func testBulkListingMatchesDirectoryNames() throws {
        try Data("a".utf8).write(to: root.appendingPathComponent("a.txt"))
        try fileManager.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
        let entries: [BulkDirectoryEntry]
        do {
            entries = try BulkDirectoryListing.list(url: root)
        } catch BulkDirectoryError.unsupported {
            throw XCTSkip("getattrlistbulk is unavailable")
        }
        XCTAssertEqual(Set(entries.map(\.name)), ["a.txt", "sub", "loop"])
        let loop = try XCTUnwrap(entries.first { $0.name == "loop" })
        XCTAssertTrue(loop.isSymbolicLink)
        XCTAssertFalse(loop.isDirectory)
        let file = try XCTUnwrap(entries.first { $0.name == "a.txt" })
        XCTAssertGreaterThan(file.allocatedSize + file.logicalSize, 0)
        let folder = try XCTUnwrap(entries.first { $0.name == "sub" })
        XCTAssertTrue(folder.isDirectory)
    }

    private func incompressible(_ count: Int, seed: Int) -> Data {
        var data = Data(count: count)
        for index in 0..<count {
            data[index] = UInt8(truncatingIfNeeded: (index &* 37 &+ seed &* 13) & 0xff)
        }
        return data
    }

    private func scan(_ scanner: DiskUsageScanner, root: URL, timeout: TimeInterval) async -> DiskUsageSnapshot? {
        await withTaskGroup(of: DiskUsageSnapshot?.self) { group in
            group.addTask { await scanner.completeScan(of: root) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                scanner.cancel()
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

private final class ScanStreamHold: @unchecked Sendable {
    var stream: AsyncStream<DiskUsageSnapshot>?
}

@_silgen_name("clonefile")
private func wayfinderCloneFile(_ source: UnsafePointer<CChar>, _ destination: UnsafePointer<CChar>, _ flags: UInt32) -> Int32

private func makeClone(from source: URL, to destination: URL) -> Bool {
    source.withUnsafeFileSystemRepresentation { sourcePointer in
        destination.withUnsafeFileSystemRepresentation { destinationPointer in
            guard let sourcePointer, let destinationPointer else { return false }
            return wayfinderCloneFile(sourcePointer, destinationPointer, 0) == 0
        }
    }
}
