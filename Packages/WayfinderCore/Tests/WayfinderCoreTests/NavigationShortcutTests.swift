import XCTest
import WayfinderCore

final class NavigationShortcutTests: XCTestCase {
    func testDefaultChordsCoverOptionAndCommandNavigation() {
        let map = NavigationShortcutMap.default
        XCTAssertEqual(map.action(matching: KeyChord(key: .leftArrow, option: true)), .back)
        XCTAssertEqual(map.action(matching: KeyChord(key: .character("["), command: true)), .back)
        XCTAssertEqual(map.action(matching: KeyChord(key: .rightArrow, option: true)), .forward)
        XCTAssertEqual(map.action(matching: KeyChord(key: .character("]"), command: true)), .forward)
        XCTAssertEqual(map.action(matching: KeyChord(key: .upArrow, option: true)), .up)
        XCTAssertEqual(map.action(matching: KeyChord(key: .upArrow, command: true)), .up)
        XCTAssertEqual(map.action(matching: KeyChord(key: .character("l"), command: true)), .editPath)
        XCTAssertEqual(map.action(matching: KeyChord(key: .character("l"), control: true)), .editPath)
        XCTAssertEqual(map.action(matching: KeyChord(key: .character("h"), command: true, shift: true)), .home)
        XCTAssertEqual(map.action(matching: KeyChord(key: .function(2))), .rename)
        XCTAssertEqual(map.displayName(for: .rename), "F2")
        XCTAssertNil(map.action(matching: KeyChord(key: .leftArrow, command: true)))
    }

    func testMouseButtonsFourAndFiveMapToBackAndForward() {
        XCTAssertEqual(MouseNavigation.action(forButtonNumber: 3), .back)
        XCTAssertEqual(MouseNavigation.action(forButtonNumber: 4), .forward)
        XCTAssertNil(MouseNavigation.action(forButtonNumber: 0))
        XCTAssertNil(MouseNavigation.action(forButtonNumber: 2))
        XCTAssertNil(MouseNavigation.action(forButtonNumber: 5))
    }

    func testRebindPersistsAndSurvivesReload() {
        let memory = InMemoryKeyValueStore()
        let store = NavigationShortcutStore(store: memory)
        store.rebind(.back, to: KeyChord(key: .character("b"), command: true, shift: true))

        XCTAssertEqual(store.action(matching: KeyChord(key: .character("b"), command: true, shift: true)), .back)
        XCTAssertNil(store.action(matching: KeyChord(key: .leftArrow, option: true)))
        XCTAssertEqual(store.chords(for: .back), [KeyChord(key: .character("b"), command: true, shift: true)])

        let reloaded = NavigationShortcutStore(store: memory)
        XCTAssertEqual(reloaded.action(matching: KeyChord(key: .character("B"), command: true, shift: true)), .back)
        XCTAssertEqual(reloaded.displayName(for: .back), "⇧⌘B")
    }

    func testRebindReportsAConflictWithoutStealingWhenAsked() {
        let store = NavigationShortcutStore(store: InMemoryKeyValueStore())
        let conflict = store.rebind(.forward, to: KeyChord(key: .leftArrow, option: true), stealConflicts: false)
        XCTAssertEqual(conflict, .back)
        XCTAssertEqual(store.action(matching: KeyChord(key: .leftArrow, option: true)), .back)
        XCTAssertEqual(store.chords(for: .forward), NavigationShortcutMap.default.chords(for: .forward))
    }

    func testRebindStealsAChordFromTheActionThatOwnedIt() {
        let store = NavigationShortcutStore(store: InMemoryKeyValueStore())
        store.rebind(.forward, to: KeyChord(key: .leftArrow, option: true))

        XCTAssertEqual(store.action(matching: KeyChord(key: .leftArrow, option: true)), .forward)
        XCTAssertFalse(store.chords(for: .back).contains(KeyChord(key: .leftArrow, option: true)))
        XCTAssertEqual(store.action(matching: KeyChord(key: .character("["), command: true)), .back)
    }

    func testRenameCanBeReboundAndReset() {
        let memory = InMemoryKeyValueStore()
        let store = NavigationShortcutStore(store: memory)
        store.rebind(.rename, to: KeyChord(key: .character("r"), command: true, shift: true))
        XCTAssertEqual(store.action(matching: KeyChord(key: .character("r"), command: true, shift: true)), .rename)
        XCTAssertNil(store.action(matching: KeyChord(key: .function(2))))

        let reloaded = NavigationShortcutStore(store: memory)
        XCTAssertEqual(reloaded.displayName(for: .rename), "⇧⌘R")

        store.reset()
        XCTAssertEqual(store.action(matching: KeyChord(key: .function(2))), .rename)
    }

    func testOlderSavedMapGainsTheDefaultRenameShortcut() throws {
        var legacy = NavigationShortcutMap.default
        legacy.chords[.rename] = nil
        let data = try PropertyListEncoder().encode(legacy)
        let memory = InMemoryKeyValueStore()
        memory.set(data, forKey: NavigationShortcutStore.storageKey)
        let store = NavigationShortcutStore(store: memory)
        XCTAssertEqual(store.action(matching: KeyChord(key: .function(2))), .rename)
    }

    func testResetRestoresTheDefaultMap() {
        let store = NavigationShortcutStore(store: InMemoryKeyValueStore())
        store.rebind(.up, to: KeyChord(key: .character("u"), command: true))
        store.reset()
        XCTAssertEqual(store.map, .default)
        XCTAssertEqual(store.action(matching: KeyChord(key: .upArrow, option: true)), .up)
    }

    func testBareKeysAreRejected() {
        let store = NavigationShortcutStore(store: InMemoryKeyValueStore())
        store.rebind(.back, to: KeyChord(key: .character("b")))
        XCTAssertEqual(store.map, .default)
    }

    func testFunctionKeysCanBeBoundWithoutAModifier() {
        let store = NavigationShortcutStore(store: InMemoryKeyValueStore())
        store.rebind(.rename, to: KeyChord(key: .function(3)))
        XCTAssertEqual(store.action(matching: KeyChord(key: .function(3))), .rename)
    }
}
