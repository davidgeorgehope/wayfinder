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
        case .f1: key = .function(1)
        case .f2: key = .function(2)
        case .f3: key = .function(3)
        case .f4: key = .function(4)
        case .f5: key = .function(5)
        case .f6: key = .function(6)
        case .f7: key = .function(7)
        case .f8: key = .function(8)
        case .f9: key = .function(9)
        case .f10: key = .function(10)
        case .f11: key = .function(11)
        case .f12: key = .function(12)
        default:
            if event.keyCode == 120 {
                key = .function(2)
            } else {
                let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
                guard chars.count == 1 else { return nil }
                key = .character(chars)
            }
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
