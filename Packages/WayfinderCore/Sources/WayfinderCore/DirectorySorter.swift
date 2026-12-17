import Foundation

public struct DirectorySorter: Equatable, Sendable {
    public var foldersOnTop: Bool
    public var key: SortKey
    public var ascending: Bool
    public var includeHidden: Bool

    public init(
        foldersOnTop: Bool = true,
        key: SortKey = .name,
        ascending: Bool = true,
        includeHidden: Bool = false
    ) {
        self.foldersOnTop = foldersOnTop
        self.key = key
        self.ascending = ascending
        self.includeHidden = includeHidden
    }

    public func sort(_ items: [DirectoryItem]) -> [DirectoryItem] {
        let visible = includeHidden ? items : items.filter { !$0.isHidden }
        let ranked = visible.enumerated().sorted { lhs, rhs in
            let comparison = compare(lhs.element, rhs.element)
            if comparison == .orderedSame { return lhs.offset < rhs.offset }
            return comparison == .orderedAscending
        }
        return ranked.map(\.element)
    }

    private func compare(_ lhs: DirectoryItem, _ rhs: DirectoryItem) -> ComparisonResult {
        if foldersOnTop, lhs.sortsAsFolder != rhs.sortsAsFolder {
            return lhs.sortsAsFolder ? .orderedAscending : .orderedDescending
        }
        let primary = compareKey(lhs, rhs)
        if primary == .orderedSame {
            return lhs.name.localizedStandardCompare(rhs.name)
        }
        if ascending { return primary }
        return primary == .orderedAscending ? .orderedDescending : .orderedAscending
    }

    private func compareKey(_ lhs: DirectoryItem, _ rhs: DirectoryItem) -> ComparisonResult {
        switch key {
        case .name:
            return lhs.name.localizedStandardCompare(rhs.name)
        case .kind:
            return lhs.kind.localizedStandardCompare(rhs.kind)
        case .size:
            return compareOptional(lhs.size ?? -1, rhs.size ?? -1)
        case .dateModified:
            let left = lhs.modificationDate ?? .distantPast
            let right = rhs.modificationDate ?? .distantPast
            return compareOptional(left, right)
        }
    }

    private func compareOptional<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}
