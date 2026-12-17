import XCTest
import WayfinderCore

final class ViewSettingsStoreTests: XCTestCase {
    func testDefaultsFoldersOnTopAndPersistsHiddenFlag() {
        let memory = InMemoryKeyValueStore()
        let store = ViewSettingsStore(store: memory)
        XCTAssertFalse(store.showHiddenFiles)
        XCTAssertTrue(store.preferences(for: URL(fileURLWithPath: "/Users/me")).foldersOnTop)
        XCTAssertEqual(store.preferences(for: URL(fileURLWithPath: "/Users/me")).sortKey, .name)

        store.showHiddenFiles = true
        let reloaded = ViewSettingsStore(store: memory)
        XCTAssertTrue(reloaded.showHiddenFiles)
    }

    func testPerFolderOverrideDoesNotLeakAndResetClearsIt() {
        let store = ViewSettingsStore(store: InMemoryKeyValueStore())
        let documents = URL(fileURLWithPath: "/Users/me/Documents")
        let downloads = URL(fileURLWithPath: "/Users/me/Downloads")

        store.updateEffective(for: documents) { prefs in
            prefs.sortKey = .size
        }
        XCTAssertEqual(store.preferences(for: downloads).sortKey, .size)
        XCTAssertTrue(store.preferences(for: downloads).ascending)

        store.setOverride(
            FolderViewPreferences(foldersOnTop: false, sortKey: .kind, ascending: true),
            for: documents
        )
        XCTAssertTrue(store.hasOverride(for: documents))
        XCTAssertEqual(store.preferences(for: documents).sortKey, .kind)
        XCTAssertFalse(store.preferences(for: documents).foldersOnTop)
        XCTAssertEqual(store.preferences(for: downloads).sortKey, .size)

        store.updateEffective(for: documents) { $0.ascending = false }
        XCTAssertFalse(store.preferences(for: documents).ascending)
        XCTAssertTrue(store.preferences(for: downloads).ascending)

        store.clearOverride(for: documents)
        XCTAssertEqual(store.preferences(for: documents).sortKey, .size)

        store.resetAllOverrides()
        XCTAssertFalse(store.showHiddenFiles)
        XCTAssertEqual(store.preferences(for: documents).sortKey, .name)
        XCTAssertTrue(store.preferences(for: documents).foldersOnTop)
        XCTAssertFalse(store.hasOverride(for: downloads))
    }

    func testCorruptPayloadFallsBackToDefaults() {
        let memory = InMemoryKeyValueStore()
        memory.set(Data("not a plist".utf8), forKey: ViewSettingsStore.storageKey)
        let store = ViewSettingsStore(store: memory)
        XCTAssertEqual(store.defaults, FolderViewPreferences())
        XCTAssertFalse(store.showHiddenFiles)
    }

    func testUserDefaultsAdapterRoundTrip() {
        let name = "wayfinder.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let store = UserDefaultsKeyValueStore(defaults: defaults)
        store.set(Data([9, 8, 7]), forKey: "sample")
        XCTAssertEqual(store.data(forKey: "sample"), Data([9, 8, 7]))
        store.set(nil, forKey: "sample")
        XCTAssertNil(store.data(forKey: "sample"))
        defaults.removePersistentDomain(forName: name)
    }

    func testSavingViewSettingsDoesNotWriteDSStore() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wayfinder-views-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = ViewSettingsStore(store: InMemoryKeyValueStore())
        store.setOverride(FolderViewPreferences(foldersOnTop: true, sortKey: .dateModified, ascending: false), for: folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertFalse(names.contains(".DS_Store"))
        XCTAssertTrue(names.isEmpty)
    }
}
