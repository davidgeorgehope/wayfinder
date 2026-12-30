import Foundation

/// Instant current-folder name filter. Matching is case- and diacritic-insensitive
/// and never walks into subfolders.
public enum FolderNameFilter {
    public static func matches(_ name: String, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if needle.isEmpty { return true }
        return name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    public static func filter(_ items: [DirectoryItem], query: String) -> [DirectoryItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if needle.isEmpty { return items }
        return items.filter { matches($0.name, query: needle) }
    }
}
