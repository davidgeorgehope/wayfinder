import Foundation
import UniformTypeIdentifiers

public enum DirectoryLoader {
    /// Reads one directory level off the caller's thread. Never creates files,
    /// including `.DS_Store`. View settings live in `ViewSettingsStore`.
    public static func load(url: URL, includingHidden: Bool) throws -> [DirectoryItem] {
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isPackageKey,
            .isHiddenKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .nameKey
        ]
        var options: FileManager.DirectoryEnumerationOptions = []
        if !includingHidden {
            options.insert(.skipsHiddenFiles)
        }
        let urls = try FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: options
        )
        return try urls.map { itemURL in
            let values = try itemURL.resourceValues(forKeys: Set(keys))
            let name = itemURL.lastPathComponent
            let isDirectory = values.isDirectory ?? false
            let isPackage = values.isPackage ?? false
            let isHidden = (values.isHidden ?? false) || name.hasPrefix(".")
            let size: Int64?
            if isDirectory && !isPackage {
                size = nil
            } else if let fileSize = values.fileSize {
                size = Int64(fileSize)
            } else {
                size = nil
            }
            return DirectoryItem(
                url: itemURL,
                name: name,
                isDirectory: isDirectory,
                isPackage: isPackage,
                isHidden: isHidden,
                size: size,
                modificationDate: values.contentModificationDate,
                kind: kindDescription(name: name, isDirectory: isDirectory, isPackage: isPackage)
            )
        }
    }

    public static func childFolderNames(in url: URL) throws -> [String] {
        try load(url: url, includingHidden: false)
            .filter(\.sortsAsFolder)
            .map(\.name)
    }

    static func kindDescription(name: String, isDirectory: Bool, isPackage: Bool) -> String {
        if isDirectory && !isPackage { return "Folder" }
        let ext = URL(fileURLWithPath: name).pathExtension
        if ext.isEmpty {
            return isPackage ? "Package" : "Document"
        }
        if let type = UTType(filenameExtension: ext), let description = type.localizedDescription, !description.isEmpty {
            return description
        }
        if isPackage { return "Package" }
        return ext.uppercased() + " File"
    }
}
