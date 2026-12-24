import Foundation

public enum FileNameError: Error, Equatable, LocalizedError, Sendable {
    case empty
    case reserved
    case invalidCharacters
    case tooLong
    case duplicate(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "The name can’t be empty."
        case .reserved:
            return "The name can’t be “.” or “..”."
        case .invalidCharacters:
            return "The name can’t contain “/” or “:”."
        case .tooLong:
            return "The name is too long. Use 255 characters or fewer."
        case .duplicate(let name):
            return "The name “\(name)” is already taken."
        }
    }
}

/// Finder-style names for new folders, duplicates, Keep Both, and rename checks.
public enum FileNameRules {
    public static let untitledFolder = "untitled folder"
    public static let maxUTF16Length = 255

    /// Rejects empty, reserved, slash/colon, and over-long names.
    /// Leading and trailing spaces are kept; a name that is only whitespace is empty.
    public static func validate(_ raw: String) -> FileNameError? {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .empty
        }
        if raw == "." || raw == ".." {
            return .reserved
        }
        if raw.contains("/") || raw.contains(":") {
            return .invalidCharacters
        }
        if raw.utf16.count > maxUTF16Length {
            return .tooLong
        }
        return nil
    }

    /// Stem selected during inline rename. Folders and extension-less files
    /// select the whole name. `.gitignore` keeps the leading dot in the stem.
    public static func renameSelection(for name: String, isDirectory: Bool) -> NSRange {
        let ns = name as NSString
        if isDirectory {
            return NSRange(location: 0, length: ns.length)
        }
        let ext = (name as NSString).pathExtension
        if ext.isEmpty {
            return NSRange(location: 0, length: ns.length)
        }
        let stemLength = ns.length - (ext as NSString).length - 1
        if stemLength <= 0 {
            return NSRange(location: 0, length: ns.length)
        }
        return NSRange(location: 0, length: stemLength)
    }

    public static func split(_ name: String, isDirectory: Bool) -> (stem: String, suffix: String) {
        if isDirectory {
            return (name, "")
        }
        let ext = (name as NSString).pathExtension
        if ext.isEmpty {
            return (name, "")
        }
        let ns = name as NSString
        let stemLength = ns.length - (ext as NSString).length - 1
        if stemLength <= 0 {
            return (name, "")
        }
        return (ns.substring(to: stemLength), "." + ext)
    }

    public static func untitledFolderName(existing: Set<String>) -> String {
        uniqueNumberedName(base: untitledFolder, suffix: "", existing: existing, startAtTwo: true)
    }

    /// `Notes.txt` → `Notes copy.txt`, then `Notes copy 2.txt`.
    public static func duplicateName(for name: String, isDirectory: Bool, existing: Set<String>) -> String {
        let parts = split(name, isDirectory: isDirectory)
        let root = copyRoot(from: parts.stem)
        let first = root + " copy" + parts.suffix
        if !contains(existing, first) {
            return first
        }
        var index = 2
        while true {
            let candidate = root + " copy \(index)" + parts.suffix
            if !contains(existing, candidate) {
                return candidate
            }
            index += 1
        }
    }

    /// Keep Both: `Notes.txt` → `Notes 2.txt`, then `Notes 3.txt`.
    public static func keepBothName(for name: String, isDirectory: Bool, existing: Set<String>) -> String {
        if !contains(existing, name) {
            return name
        }
        let parts = split(name, isDirectory: isDirectory)
        return uniqueNumberedName(base: parts.stem, suffix: parts.suffix, existing: existing, startAtTwo: true)
    }

    public static func contains(_ existing: Set<String>, _ name: String) -> Bool {
        existing.contains { $0.compare(name, options: [.caseInsensitive, .literal]) == .orderedSame }
    }

    public static func caseInsensitiveSet(_ names: some Sequence<String>) -> Set<String> {
        Set(names)
    }

    private static func uniqueNumberedName(base: String, suffix: String, existing: Set<String>, startAtTwo: Bool) -> String {
        let first = base + suffix
        if startAtTwo {
            if !contains(existing, first) {
                return first
            }
        }
        var index = startAtTwo ? 2 : 1
        while true {
            let candidate = "\(base) \(index)\(suffix)"
            if !contains(existing, candidate) {
                return candidate
            }
            index += 1
        }
    }

    /// Strips a trailing ` copy` or ` copy N` so a second Duplicate increments.
    private static func copyRoot(from stem: String) -> String {
        let ns = stem as NSString
        let pattern = #"^(.*) copy(?: \d+)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return stem }
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: stem, range: range), match.numberOfRanges == 2 else {
            return stem
        }
        let root = ns.substring(with: match.range(at: 1))
        return root.isEmpty ? stem : root
    }
}
