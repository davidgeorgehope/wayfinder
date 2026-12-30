import Foundation

public enum NavigationAction: String, CaseIterable, Codable, Sendable {
    case back
    case forward
    case up
    case home
    case editPath
    case openSelection
    case rename

    public var title: String {
        switch self {
        case .back: return "Back"
        case .forward: return "Forward"
        case .up: return "Up"
        case .home: return "Home"
        case .editPath: return "Edit Path"
        case .openSelection: return "Open Selection"
        case .rename: return "Rename"
        }
    }
}

public enum ShortcutKey: Equatable, Codable, Sendable, Hashable {
    case character(String)
    case leftArrow
    case rightArrow
    case upArrow
    case downArrow
    /// Function-row keys such as F2. These may be bound with no modifier.
    case function(Int)

    public var displayName: String {
        switch self {
        case .character(let value):
            if value == "[" || value == "]" { return value }
            return value.uppercased()
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        case .function(let number): return "F\(number)"
        }
    }

    public var isFunctionKey: Bool {
        if case .function = self { return true }
        return false
    }
}

public struct KeyChord: Equatable, Codable, Sendable, Hashable {
    public var key: ShortcutKey
    public var command: Bool
    public var option: Bool
    public var control: Bool
    public var shift: Bool

    public init(
        key: ShortcutKey,
        command: Bool = false,
        option: Bool = false,
        control: Bool = false,
        shift: Bool = false
    ) {
        self.key = Self.normalized(key)
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    public var displayName: String {
        var text = ""
        if control { text += "⌃" }
        if option { text += "⌥" }
        if shift { text += "⇧" }
        if command { text += "⌘" }
        return text + key.displayName
    }

    public var hasModifier: Bool {
        command || option || control || shift
    }

    /// Navigation chords need a modifier. Function keys such as F2 may stand alone.
    public var isBindable: Bool {
        hasModifier || key.isFunctionKey
    }

    private static func normalized(_ key: ShortcutKey) -> ShortcutKey {
        if case .character(let value) = key {
            return .character(value.lowercased())
        }
        return key
    }
}

/// Mouse buttons 4 and 5, using `NSEvent.buttonNumber` (0-based).
public enum MouseNavigation {
    public static func action(forButtonNumber number: Int) -> NavigationAction? {
        switch number {
        case 3: return .back
        case 4: return .forward
        default: return nil
        }
    }
}

public struct NavigationShortcutMap: Equatable, Codable, Sendable {
    public var chords: [NavigationAction: [KeyChord]]

    public init(chords: [NavigationAction: [KeyChord]]) {
        self.chords = chords
    }

    public static let `default` = NavigationShortcutMap(chords: [
        .back: [
            KeyChord(key: .leftArrow, option: true),
            KeyChord(key: .character("["), command: true)
        ],
        .forward: [
            KeyChord(key: .rightArrow, option: true),
            KeyChord(key: .character("]"), command: true)
        ],
        .up: [
            KeyChord(key: .upArrow, option: true),
            KeyChord(key: .upArrow, command: true)
        ],
        .home: [
            KeyChord(key: .character("h"), command: true, shift: true)
        ],
        .editPath: [
            KeyChord(key: .character("l"), command: true),
            KeyChord(key: .character("l"), control: true)
        ],
        .openSelection: [
            KeyChord(key: .downArrow, option: true)
        ],
        .rename: [
            KeyChord(key: .function(2))
        ]
    ])

    public func chords(for action: NavigationAction) -> [KeyChord] {
        chords[action] ?? []
    }

    public func displayName(for action: NavigationAction) -> String {
        let names = chords(for: action).map(\.displayName)
        return names.isEmpty ? "None" : names.joined(separator: "  ")
    }

    public func action(matching chord: KeyChord) -> NavigationAction? {
        let needle = KeyChord(
            key: chord.key,
            command: chord.command,
            option: chord.option,
            control: chord.control,
            shift: chord.shift
        )
        for action in NavigationAction.allCases {
            if chords(for: action).contains(needle) {
                return action
            }
        }
        return nil
    }

    public func action(owning chord: KeyChord, excluding action: NavigationAction) -> NavigationAction? {
        let needle = KeyChord(
            key: chord.key,
            command: chord.command,
            option: chord.option,
            control: chord.control,
            shift: chord.shift
        )
        for other in NavigationAction.allCases where other != action {
            if chords(for: other).contains(needle) {
                return other
            }
        }
        return nil
    }

    /// Replaces every chord for `action` with `chord`. When `stealConflicts`
    /// is false, a chord already used by another action is left unchanged and
    /// that action is returned. When true, the same chord is removed from any
    /// other action so two commands cannot share a key.
    @discardableResult
    public mutating func rebind(
        _ action: NavigationAction,
        to chord: KeyChord,
        stealConflicts: Bool = true
    ) -> NavigationAction? {
        guard chord.isBindable else { return nil }
        if let owner = action(owning: chord, excluding: action) {
            if !stealConflicts {
                return owner
            }
            for other in NavigationAction.allCases where other != action {
                chords[other] = chords(for: other).filter { $0 != chord }
            }
        } else {
            for other in NavigationAction.allCases where other != action {
                chords[other] = chords(for: other).filter { $0 != chord }
            }
        }
        chords[action] = [chord]
        return nil
    }

    /// Older saved maps predate Rename. Fill any missing action from the defaults
    /// so F2 still works after an upgrade.
    public mutating func fillMissingActionsFromDefaults() {
        for action in NavigationAction.allCases where chords[action] == nil {
            chords[action] = Self.default.chords(for: action)
        }
    }

    public mutating func reset() {
        self = .default
    }
}

extension Notification.Name {
    public static let wayfinderNavigationShortcutsChanged = Notification.Name("wayfinderNavigationShortcutsChanged")
}

public final class NavigationShortcutStore {
    public static let storageKey = "navigationShortcuts.v1"

    public private(set) var map: NavigationShortcutMap
    private let store: KeyValueStoring

    public init(store: KeyValueStoring) {
        self.store = store
        if let data = store.data(forKey: Self.storageKey),
           var decoded = try? PropertyListDecoder().decode(NavigationShortcutMap.self, from: data) {
            decoded.fillMissingActionsFromDefaults()
            map = decoded
        } else {
            map = .default
        }
    }

    public func chords(for action: NavigationAction) -> [KeyChord] {
        map.chords(for: action)
    }

    public func displayName(for action: NavigationAction) -> String {
        map.displayName(for: action)
    }

    public func action(matching chord: KeyChord) -> NavigationAction? {
        map.action(matching: chord)
    }

    public func conflict(rebinding action: NavigationAction, to chord: KeyChord) -> NavigationAction? {
        map.action(owning: chord, excluding: action)
    }

    @discardableResult
    public func rebind(
        _ action: NavigationAction,
        to chord: KeyChord,
        stealConflicts: Bool = true
    ) -> NavigationAction? {
        let conflict = map.rebind(action, to: chord, stealConflicts: stealConflicts)
        if conflict == nil, chord.isBindable {
            save()
        }
        return conflict
    }

    public func reset() {
        map.reset()
        save()
    }

    private func save() {
        guard let data = try? PropertyListEncoder().encode(map) else { return }
        store.set(data, forKey: Self.storageKey)
    }
}
