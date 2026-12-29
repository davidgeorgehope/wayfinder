import AppKit
import WayfinderCore

extension KeyChord {
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key: ShortcutKey
        switch event.specialKey {
        case .leftArrow: key = .leftArrow
        case .rightArrow: key = .rightArrow
        case .upArrow: key = .upArrow
        case .downArrow: key = .downArrow
        default:
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            guard chars.count == 1 else { return nil }
            key = .character(chars)
        }
        self.init(
            key: key,
            command: flags.contains(.command),
            option: flags.contains(.option),
            control: flags.contains(.control),
            shift: flags.contains(.shift)
        )
    }
}
