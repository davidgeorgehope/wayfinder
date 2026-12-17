import Foundation

public struct PathSegment: Equatable, Sendable {
    public var title: String
    public var url: URL

    public init(title: String, url: URL) {
        self.title = title
        self.url = url
    }
}

public struct CompletionQuery: Equatable, Sendable {
    public var directory: URL
    public var partial: String
    /// Text up to and including the final slash, kept so `~/Do` completes to `~/Downloads/`.
    public var preservedPrefix: String
    /// Input rewritten for the field, such as `~` becoming `~/`.
    public var normalizedInput: String

    public init(directory: URL, partial: String, preservedPrefix: String, normalizedInput: String) {
        self.directory = directory
        self.partial = partial
        self.preservedPrefix = preservedPrefix
        self.normalizedInput = normalizedInput
    }
}

public struct PathCompletion: Equatable, Sendable {
    public var text: String
    public var matches: [String]

    public init(text: String, matches: [String]) {
        self.text = text
        self.matches = matches
    }
}

public struct PathResolver {
    public var homeDirectory: URL
    public var volumeName: (URL) -> String

    public init(
        homeDirectory: URL,
        volumeName: @escaping (URL) -> String = { url in
            if url.canonicalForNavigation.path == "/" { return "Macintosh HD" }
            let name = url.lastPathComponent
            return name.isEmpty ? "Volume" : name
        }
    ) {
        self.homeDirectory = homeDirectory
        self.volumeName = volumeName
    }

    public func resolve(_ raw: String, relativeTo current: URL) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return current.canonicalForNavigation
        }
        if trimmed == "~" {
            return homeDirectory.canonicalForNavigation
        }
        if trimmed.hasPrefix("~/") {
            let rest = String(trimmed.dropFirst(2))
            let base = homeDirectory.canonicalForNavigation
            if rest.isEmpty { return base }
            return base.appendingPathComponent(rest).canonicalForNavigation
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed).canonicalForNavigation
        }
        return current.canonicalForNavigation.appendingPathComponent(trimmed).canonicalForNavigation
    }

    public func editablePath(for url: URL) -> String {
        let home = homeDirectory.canonicalForNavigation
        let path = url.canonicalForNavigation.path
        let homePath = home.path
        if path == homePath { return "~" }
        let prefix = homePath == "/" ? "/" : homePath + "/"
        if path.hasPrefix(prefix) {
            let rest = path.dropFirst(homePath.count)
            return "~" + rest
        }
        return path
    }

    public func breadcrumbSegments(for url: URL) -> [PathSegment] {
        let url = url.canonicalForNavigation
        let home = homeDirectory.canonicalForNavigation
        if url.representsSameLocation(as: home) || url.isDescendantOfLocation(home) {
            var segments = [PathSegment(title: "Home", url: home)]
            var walking = home
            for component in relativeComponents(from: home, to: url) {
                walking = walking.appendingPathComponent(component).canonicalForNavigation
                segments.append(PathSegment(title: component, url: walking))
            }
            return segments
        }

        let components = url.pathComponents
        if components.count >= 3, components[1] == "Volumes" {
            let volumeRoot = URL(fileURLWithPath: "/Volumes/\(components[2])").canonicalForNavigation
            var segments = [PathSegment(title: volumeName(volumeRoot), url: volumeRoot)]
            var walking = volumeRoot
            for component in components.dropFirst(3) {
                walking = walking.appendingPathComponent(component).canonicalForNavigation
                segments.append(PathSegment(title: component, url: walking))
            }
            return segments
        }

        let root = URL(fileURLWithPath: "/").canonicalForNavigation
        var segments = [PathSegment(title: volumeName(root), url: root)]
        var walking = root
        for component in components.dropFirst() where component != "/" {
            walking = walking.appendingPathComponent(component).canonicalForNavigation
            segments.append(PathSegment(title: component, url: walking))
        }
        return segments
    }

    public func completionQuery(_ input: String, relativeTo current: URL) -> CompletionQuery {
        var text = input
        if text == "~" { text = "~/" }
        let directoryPart: String
        let partial: String
        if let slash = text.lastIndex(of: "/") {
            directoryPart = String(text[...slash])
            partial = String(text[text.index(after: slash)...])
        } else {
            directoryPart = ""
            partial = text
        }
        let directory = resolve(directoryPart.isEmpty ? "." : directoryPart, relativeTo: current)
        return CompletionQuery(
            directory: directory,
            partial: partial,
            preservedPrefix: directoryPart,
            normalizedInput: text
        )
    }

    /// Completes `partial` against folder names and rebuilds the field text.
    /// A unique match gains a trailing slash so the next Tab looks inside it.
    public func complete(partial: String, preservedPrefix: String, candidateNames: [String]) -> PathCompletion {
        let folders = candidateNames
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if partial.isEmpty {
            return PathCompletion(text: preservedPrefix, matches: folders)
        }
        let matches = folders.filter { $0.range(of: partial, options: [.anchored, .caseInsensitive]) != nil }
        guard !matches.isEmpty else {
            return PathCompletion(text: preservedPrefix + partial, matches: [])
        }
        if matches.count == 1, let only = matches.first {
            return PathCompletion(text: preservedPrefix + only + "/", matches: matches)
        }
        let common = commonPrefix(of: matches)
        return PathCompletion(text: preservedPrefix + common, matches: matches)
    }

    private func relativeComponents(from ancestor: URL, to url: URL) -> [String] {
        let base = ancestor.canonicalForNavigation.pathComponents
        let full = url.canonicalForNavigation.pathComponents
        guard full.count >= base.count else { return [] }
        if Array(full.prefix(base.count)) != base { return [] }
        return Array(full.dropFirst(base.count)).filter { $0 != "/" }
    }

    private func commonPrefix(of names: [String]) -> String {
        guard let first = names.first else { return "" }
        var count = first.count
        for name in names.dropFirst() {
            let limit = min(count, name.count)
            var index = 0
            let firstChars = Array(first)
            let nameChars = Array(name)
            while index < limit {
                if String(firstChars[index]).lowercased() != String(nameChars[index]).lowercased() {
                    break
                }
                index += 1
            }
            count = index
            if count == 0 { break }
        }
        return String(first.prefix(count))
    }
}
