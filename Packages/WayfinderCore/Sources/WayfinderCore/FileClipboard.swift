import Foundation

public enum FileClipboardMode: String, Equatable, Sendable {
    case copy
    case cut
}

public struct FileClipboardSnapshot: Equatable, Sendable {
    public var urls: [URL]
    public var mode: FileClipboardMode

    public init(urls: [URL], mode: FileClipboardMode) {
        self.urls = urls
        self.mode = mode
    }

    public var isEmpty: Bool { urls.isEmpty }
}

/// Holds the files marked by Cut or Copy.
/// The snapshot is independent of the folder on screen, so a pending cut
/// survives navigation until Paste or Escape.
public final class FileClipboard {
    public private(set) var snapshot: FileClipboardSnapshot?
    /// Copy that was on the clipboard before the current cut, restored by Escape.
    private var copyBeforeCut: FileClipboardSnapshot?

    public init() {}

    public var urls: [URL] { snapshot?.urls ?? [] }

    public var mode: FileClipboardMode? { snapshot?.mode }

    public var hasItems: Bool { !(snapshot?.urls.isEmpty ?? true) }

    public var hasPendingCut: Bool { snapshot?.mode == .cut && hasItems }

    public var pendingCutURLs: [URL] { hasPendingCut ? urls : [] }

    public func copy(_ urls: [URL]) {
        copyBeforeCut = nil
        replace(urls, mode: .copy)
    }

    public func cut(_ urls: [URL]) {
        if snapshot?.mode == .copy {
            copyBeforeCut = snapshot
        } else if snapshot?.mode != .cut {
            copyBeforeCut = nil
        }
        replace(urls, mode: .cut)
    }

    public func clear() {
        snapshot = nil
        copyBeforeCut = nil
    }

    /// Escape cancels a pending cut. A copy made before that cut is restored.
    /// Copied items that were never cut stay available to paste again.
    @discardableResult
    public func cancelPendingCut() -> Bool {
        guard hasPendingCut else { return false }
        if let copyBeforeCut, !copyBeforeCut.isEmpty {
            snapshot = copyBeforeCut
        } else {
            snapshot = nil
        }
        copyBeforeCut = nil
        return true
    }

    public func isPendingCut(_ url: URL) -> Bool {
        guard hasPendingCut else { return false }
        return urls.contains { $0.representsSameLocation(as: url) }
    }

    /// `Cmd+V` moves a cut and copies a copy. `forceMove` is `Cmd+Option+V`.
    public func transferMode(forceMove: Bool) -> TransferMode? {
        guard hasItems else { return nil }
        if forceMove || snapshot?.mode == .cut {
            return .move
        }
        return .copy
    }

    /// A finished cut-paste consumes the clipboard. Copy stays for another paste.
    /// Stop keeps any cut items that were not moved.
    public func notePasteOutcome(completedSources: [URL], stopped: Bool, mode: TransferMode) {
        guard snapshot?.mode == .cut, mode == .move else { return }
        if !stopped {
            snapshot = nil
            copyBeforeCut = nil
            return
        }
        let remaining = urls.filter { url in
            !completedSources.contains { $0.representsSameLocation(as: url) }
        }
        snapshot = remaining.isEmpty ? nil : FileClipboardSnapshot(urls: remaining, mode: .cut)
    }

    private func replace(_ urls: [URL], mode: FileClipboardMode) {
        let unique = uniqueURLs(urls)
        snapshot = unique.isEmpty ? nil : FileClipboardSnapshot(urls: unique, mode: mode)
    }

    private func uniqueURLs(_ urls: [URL]) -> [URL] {
        var seen: [URL] = []
        for url in urls {
            if !seen.contains(where: { $0.representsSameLocation(as: url) }) {
                seen.append(url)
            }
        }
        return seen
    }
}
