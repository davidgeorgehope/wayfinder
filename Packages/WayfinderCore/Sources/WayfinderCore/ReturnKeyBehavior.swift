import Foundation

/// What Return does on the file list. Open is the default so Return is not a rename trap.
public enum ReturnKeyBehavior: String, Codable, CaseIterable, Sendable, Equatable {
    case open
    case rename
}

public enum FileListReturnAction: Equatable, Sendable {
    case openSelection
    case renameSelection
    case none
}

public enum FileListKeyboard {
    /// Return on the file list. Inline rename keeps Return for committing the name.
    public static func actionForReturn(
        behavior: ReturnKeyBehavior,
        hasSelection: Bool,
        isRenaming: Bool
    ) -> FileListReturnAction {
        if isRenaming { return .none }
        guard hasSelection else { return .none }
        switch behavior {
        case .open:
            return .openSelection
        case .rename:
            return .renameSelection
        }
    }
}
