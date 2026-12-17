import Foundation

public struct NavigationSnapshot: Equatable, Sendable {
    public var url: URL
    public var selectedItemURLs: [URL]
    public var scrollOffset: Double
    /// When true, the file list scrolls the restored selection into view
    /// instead of applying `scrollOffset`. Going up uses this so the folder
    /// you just left is visible in its parent.
    public var scrollsSelectionIntoView: Bool

    public init(
        url: URL,
        selectedItemURLs: [URL] = [],
        scrollOffset: Double = 0,
        scrollsSelectionIntoView: Bool = false
    ) {
        self.url = url
        self.selectedItemURLs = selectedItemURLs
        self.scrollOffset = scrollOffset
        self.scrollsSelectionIntoView = scrollsSelectionIntoView
    }
}

/// Per-window back/forward stack. Going to a new folder after Back drops the
/// forward branch. The caller updates selection and scroll on `current`
/// before leaving a folder so Back can restore them.
public final class NavigationHistory {
    public private(set) var current: NavigationSnapshot
    private var backStack: [NavigationSnapshot] = []
    private var forwardStack: [NavigationSnapshot] = []

    public init(current: NavigationSnapshot) {
        self.current = current
    }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    public func updatePresentation(selectedItemURLs: [URL], scrollOffset: Double) {
        current.selectedItemURLs = selectedItemURLs
        current.scrollOffset = scrollOffset
        current.scrollsSelectionIntoView = false
    }

    /// Push `current` and move to `snapshot`, clearing forward history.
    /// Visiting the folder you are already in does not grow the stack.
    @discardableResult
    public func navigate(to snapshot: NavigationSnapshot) -> NavigationSnapshot {
        if snapshot.url.representsSameLocation(as: current.url) {
            current.selectedItemURLs = snapshot.selectedItemURLs
            current.scrollOffset = snapshot.scrollOffset
            current.scrollsSelectionIntoView = snapshot.scrollsSelectionIntoView
            return current
        }
        backStack.append(current)
        forwardStack.removeAll()
        current = snapshot
        return current
    }

    @discardableResult
    public func goBack() -> NavigationSnapshot? {
        guard let previous = backStack.popLast() else { return nil }
        forwardStack.append(current)
        current = previous
        return current
    }

    @discardableResult
    public func goForward() -> NavigationSnapshot? {
        guard let next = forwardStack.popLast() else { return nil }
        backStack.append(current)
        current = next
        return current
    }

    /// Record a visit to the parent directory and select the folder just left.
    /// Returns nil at the volume root, leaving the stack unchanged.
    @discardableResult
    public func goUp() -> NavigationSnapshot? {
        let currentURL = current.url.canonicalForNavigation
        if currentURL.path == "/" { return nil }
        let parent = currentURL.deletingLastPathComponent().canonicalForNavigation
        if parent.representsSameLocation(as: currentURL) { return nil }
        let snapshot = NavigationSnapshot(
            url: parent,
            selectedItemURLs: [currentURL],
            scrollOffset: 0,
            scrollsSelectionIntoView: true
        )
        return navigate(to: snapshot)
    }
}
