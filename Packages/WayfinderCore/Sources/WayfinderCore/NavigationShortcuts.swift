import Foundation

public enum NavigationAction: String, CaseIterable, Codable, Sendable {
    case back
    case forward
    case up
    case home
    case editPath
    case openSelection

    public var title: String {
        switch self {
        case .back: return "Back"
        case .forward: return "Forward"
        case .up: return "Up"
        case .home: return "Home"
        case .editPath: return "Edit Path"
        case .openSelection: return "Open Selection"
        }
    }
}

public enum ShortcutKey: Equatable, Codable, Sendable, Hashable {
    case character(String)
    case leftArrow
    case rightArrow
    case upArrow
    case downArrow

    public var displayName: String {
        switch self {
        case .character(let value):
            if value == "[" || value == "]" { return value }
            return value.uppercased()
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        }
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

    /// Replaces every chord for `action` with `chord`. The same chord is
    /// removed from any other action so two commands cannot share a key.
    public mutating func rebind(_ action: NavigationAction, to chord: KeyChord) {
        guard chord.hasModifier else { return }
        for other in NavigationAction.allCases where other != action {
            chords[other] = chords(for: other).filter { $0 != chord }
        }
        chords[action] = [chord]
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
           let decoded = try? PropertyListDecoder().decode(NavigationShortcutMap.self, from: data) {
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

    public func rebind(_ action: NavigationAction, to chord: KeyChord) {
        map.rebind(action, to: chord)
        save()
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
