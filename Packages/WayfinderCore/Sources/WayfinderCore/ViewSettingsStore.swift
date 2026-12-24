import Foundation

public struct FolderViewPreferences: Equatable, Codable, Sendable {
    public var foldersOnTop: Bool
    public var sortKey: SortKey
    public var ascending: Bool

    public init(foldersOnTop: Bool = true, sortKey: SortKey = .name, ascending: Bool = true) {
        self.foldersOnTop = foldersOnTop
        self.sortKey = sortKey
        self.ascending = ascending
    }
}

public protocol KeyValueStoring: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

public final class InMemoryKeyValueStore: KeyValueStoring {
    private var storage: [String: Data] = [:]

    public init() {}

    public func data(forKey key: String) -> Data? { storage[key] }

    public func set(_ data: Data?, forKey key: String) {
        if let data {
            storage[key] = data
        } else {
            storage.removeValue(forKey: key)
        }
    }
}

public final class UserDefaultsKeyValueStore: KeyValueStoring {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    public func set(_ data: Data?, forKey key: String) {
        defaults.set(data, forKey: key)
    }
}

/// Global view defaults plus explicit per-folder overrides.
/// Persisted in app storage. Wayfinder does not write `.DS_Store`.
public final class ViewSettingsStore {
    public static let storageKey = "viewSettings.v1"
    /// Separate from `storageKey` so an older view-settings payload still loads.
    public static let returnKeyStorageKey = "returnKeyBehavior.v1"

    public var showHiddenFiles: Bool {
        didSet { save() }
    }

    /// Return opens by default. Rename restores the macOS Finder-style trap on purpose.
    public var returnKeyBehavior: ReturnKeyBehavior {
        didSet { saveReturnKeyBehavior() }
    }

    public private(set) var defaults: FolderViewPreferences
    private var overrides: [String: FolderViewPreferences]
    private let store: KeyValueStoring

    public init(store: KeyValueStoring) {
        self.store = store
        if let data = store.data(forKey: Self.storageKey),
           let payload = try? PropertyListDecoder().decode(Payload.self, from: data) {
            showHiddenFiles = payload.showHiddenFiles
            defaults = payload.defaults
            overrides = payload.overrides
        } else {
            showHiddenFiles = false
            defaults = FolderViewPreferences()
            overrides = [:]
        }
        if let data = store.data(forKey: Self.returnKeyStorageKey),
           let raw = String(data: data, encoding: .utf8),
           let behavior = ReturnKeyBehavior(rawValue: raw) {
            returnKeyBehavior = behavior
        } else {
            returnKeyBehavior = .open
        }
    }

    public func preferences(for url: URL) -> FolderViewPreferences {
        overrides[url.canonicalForNavigation.path] ?? defaults
    }

    public func hasOverride(for url: URL) -> Bool {
        overrides[url.canonicalForNavigation.path] != nil
    }

    public func setDefault(_ preferences: FolderViewPreferences) {
        defaults = preferences
        save()
    }

    public func setOverride(_ preferences: FolderViewPreferences, for url: URL) {
        overrides[url.canonicalForNavigation.path] = preferences
        save()
    }

    public func clearOverride(for url: URL) {
        overrides.removeValue(forKey: url.canonicalForNavigation.path)
        save()
    }

    public func resetAllOverrides() {
        overrides.removeAll()
        defaults = FolderViewPreferences()
        showHiddenFiles = false
        save()
    }

    private func saveReturnKeyBehavior() {
        store.set(Data(returnKeyBehavior.rawValue.utf8), forKey: Self.returnKeyStorageKey)
    }

    /// Column clicks and the View menu edit the override when one exists, otherwise the global default.
    public func updateEffective(for url: URL, _ mutate: (inout FolderViewPreferences) -> Void) {
        let key = url.canonicalForNavigation.path
        if var existing = overrides[key] {
            mutate(&existing)
            overrides[key] = existing
        } else {
            mutate(&defaults)
        }
        save()
    }

    private func save() {
        let payload = Payload(showHiddenFiles: showHiddenFiles, defaults: defaults, overrides: overrides)
        guard let data = try? PropertyListEncoder().encode(payload) else { return }
        store.set(data, forKey: Self.storageKey)
    }

    private struct Payload: Codable {
        var showHiddenFiles: Bool
        var defaults: FolderViewPreferences
        var overrides: [String: FolderViewPreferences]
    }
}
