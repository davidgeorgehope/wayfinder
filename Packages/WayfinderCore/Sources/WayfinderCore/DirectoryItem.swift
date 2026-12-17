import Foundation

public enum SortKey: String, Codable, Equatable, Sendable, CaseIterable {
    case name
    case dateModified
    case size
    case kind

    /// First click on a column: names A→Z, dates and sizes newest/largest first.
    public var preferredInitialAscending: Bool {
        switch self {
        case .name, .kind:
            return true
        case .dateModified, .size:
            return false
        }
    }
}

public struct DirectoryItem: Equatable, Identifiable, Sendable {
    public var id: URL { url }
    public var url: URL
    public var name: String
    public var isDirectory: Bool
    public var isPackage: Bool
    public var isHidden: Bool
    public var size: Int64?
    public var modificationDate: Date?
    public var kind: String

    public init(
        url: URL,
        name: String,
        isDirectory: Bool,
        isPackage: Bool = false,
        isHidden: Bool = false,
        size: Int64? = nil,
        modificationDate: Date? = nil,
        kind: String
    ) {
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.size = size
        self.modificationDate = modificationDate
        self.kind = kind
    }

    /// Real folders sort above files. Bundles such as `.app` sort with files.
    public var sortsAsFolder: Bool {
        isDirectory && !isPackage
    }
}
