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
        XCTAssertEqual(store.returnKeyBehavior, .open)
    }

    func testReturnKeyDefaultsToOpenAndPersistsRename() {
        let memory = InMemoryKeyValueStore()
        let store = ViewSettingsStore(store: memory)
        XCTAssertEqual(store.returnKeyBehavior, .open)

        store.returnKeyBehavior = .rename
        let reloaded = ViewSettingsStore(store: memory)
        XCTAssertEqual(reloaded.returnKeyBehavior, .rename)

        reloaded.returnKeyBehavior = .open
        XCTAssertEqual(ViewSettingsStore(store: memory).returnKeyBehavior, .open)
    }

    func testUnknownReturnKeyValueFallsBackToOpen() {
        let memory = InMemoryKeyValueStore()
        memory.set(Data("sideways".utf8), forKey: ViewSettingsStore.returnKeyStorageKey)
        let store = ViewSettingsStore(store: memory)
        XCTAssertEqual(store.returnKeyBehavior, .open)
    }

    func testLegacyViewSettingsPayloadKeepsFolderChoicesAndOpensOnReturn() throws {
        let memory = InMemoryKeyValueStore()
        let legacy = LegacyViewPayload(
            showHiddenFiles: true,
            defaults: FolderViewPreferences(foldersOnTop: false, sortKey: .size, ascending: false),
            overrides: [:]
        )
        memory.set(try PropertyListEncoder().encode(legacy), forKey: ViewSettingsStore.storageKey)

        let store = ViewSettingsStore(store: memory)
        XCTAssertTrue(store.showHiddenFiles)
        XCTAssertEqual(store.defaults.sortKey, .size)
        XCTAssertFalse(store.defaults.foldersOnTop)
        XCTAssertEqual(store.returnKeyBehavior, .open)
    }

    func testCorruptPayloadFallsBackToDefaults() {
        let memory = InMemoryKeyValueStore()
        memory.set(Data("not a plist".utf8), forKey: ViewSettingsStore.storageKey)
        let store = ViewSettingsStore(store: memory)
        XCTAssertEqual(store.defaults, FolderViewPreferences())
        XCTAssertFalse(store.showHiddenFiles)
        XCTAssertEqual(store.returnKeyBehavior, .open)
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

    func testChangingTheDefaultLeavesAnExplicitOverrideAlone() {
        let store = ViewSettingsStore(store: InMemoryKeyValueStore())
        let documents = URL(fileURLWithPath: "/Users/me/Documents")
        let downloads = URL(fileURLWithPath: "/Users/me/Downloads")

        store.setOverride(
            FolderViewPreferences(foldersOnTop: false, sortKey: .kind, ascending: false),
            for: documents
        )
        store.setDefault(FolderViewPreferences(foldersOnTop: true, sortKey: .size, ascending: false))

        XCTAssertEqual(store.preferences(for: documents).sortKey, .kind)
        XCTAssertFalse(store.preferences(for: documents).foldersOnTop)
        XCTAssertEqual(store.preferences(for: downloads).sortKey, .size)
        XCTAssertTrue(store.preferences(for: downloads).foldersOnTop)
        XCTAssertFalse(store.preferences(for: downloads).ascending)
    }

    func testOverridesSurviveReloadFromTheSameStore() {
        let memory = InMemoryKeyValueStore()
        let store = ViewSettingsStore(store: memory)
        let photos = URL(fileURLWithPath: "/Volumes/Archive/Photos")
        store.setOverride(
            FolderViewPreferences(foldersOnTop: false, sortKey: .dateModified, ascending: false),
            for: photos
        )

        let reloaded = ViewSettingsStore(store: memory)
        XCTAssertTrue(reloaded.hasOverride(for: photos))
        XCTAssertEqual(reloaded.preferences(for: photos).sortKey, .dateModified)
        XCTAssertFalse(reloaded.preferences(for: photos).foldersOnTop)
        XCTAssertFalse(reloaded.preferences(for: photos).ascending)
    }

    func testOverrideFollowsTheVolumeWhenTheMountPathChanges() {
        let firstMount = URL(fileURLWithPath: "/Volumes/Archive/Photos")
        let remount = URL(fileURLWithPath: "/Volumes/Archive 1/Photos")
        let otherFolder = URL(fileURLWithPath: "/Volumes/Archive 1/Movies")
        let identity: (URL) -> String = { url in
            let name = url.lastPathComponent
            return "uuid:ARCHIVE-UUID|/\(name)"
        }
        let memory = InMemoryKeyValueStore()
        let store = ViewSettingsStore(store: memory, identityKey: identity)
        store.setOverride(
            FolderViewPreferences(foldersOnTop: true, sortKey: .kind, ascending: true),
            for: firstMount
        )

        XCTAssertTrue(store.hasOverride(for: remount))
        XCTAssertEqual(store.preferences(for: remount).sortKey, .kind)
        XCTAssertFalse(store.hasOverride(for: otherFolder))
        XCTAssertEqual(store.preferences(for: otherFolder).sortKey, .name)

        let reloaded = ViewSettingsStore(store: memory, identityKey: identity)
        XCTAssertEqual(reloaded.preferences(for: remount).sortKey, .kind)
        XCTAssertTrue(reloaded.preferences(for: remount).foldersOnTop)
    }

    func testLegacyPathOverrideStillAppliesAndMovesToTheStableKey() throws {
        let memory = InMemoryKeyValueStore()
        let documents = URL(fileURLWithPath: "/Users/me/Documents")
        let legacy = LegacyViewPayload(
            showHiddenFiles: false,
            defaults: FolderViewPreferences(),
            overrides: [
                documents.path: FolderViewPreferences(foldersOnTop: false, sortKey: .size, ascending: true)
            ]
        )
        memory.set(try PropertyListEncoder().encode(legacy), forKey: ViewSettingsStore.storageKey)

        let identity: (URL) -> String = { url in
            "uuid:BOOT|\(url.canonicalForNavigation.path)"
        }
        let store = ViewSettingsStore(store: memory, identityKey: identity)
        XCTAssertTrue(store.hasOverride(for: documents))
        XCTAssertEqual(store.preferences(for: documents).sortKey, .size)
        XCTAssertFalse(store.preferences(for: documents).foldersOnTop)

        store.updateEffective(for: documents) { $0.ascending = false }
        let reloaded = ViewSettingsStore(store: memory, identityKey: identity)
        XCTAssertFalse(reloaded.preferences(for: documents).ascending)
        XCTAssertEqual(reloaded.preferences(for: documents).sortKey, .size)

        let otherPath = URL(fileURLWithPath: "/Users/me/Documents-copy")
        XCTAssertFalse(reloaded.hasOverride(for: otherPath))
    }
}

/// Matches the view-settings payload written before Return-key behavior existed.
private struct LegacyViewPayload: Codable {
    var showHiddenFiles: Bool
    var defaults: FolderViewPreferences
    var overrides: [String: FolderViewPreferences]
}
