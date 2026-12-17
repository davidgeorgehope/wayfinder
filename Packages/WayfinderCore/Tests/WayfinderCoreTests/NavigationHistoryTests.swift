import XCTest
import WayfinderCore

final class NavigationHistoryTests: XCTestCase {
    private func url(_ path: String) -> URL {
        URL(fileURLWithPath: path)
    }

    private func history(at path: String) -> NavigationHistory {
        NavigationHistory(current: NavigationSnapshot(url: url(path)))
    }

    func testBackRestoresSelectionAndScroll() {
        let history = history(at: "/Users/me")
        let notes = url("/Users/me/Documents/Notes.txt")
        history.updatePresentation(selectedItemURLs: [notes], scrollOffset: 240)
        history.navigate(to: NavigationSnapshot(url: url("/Users/me/Documents")))
        history.updatePresentation(selectedItemURLs: [], scrollOffset: 12)

        let restored = history.goBack()

        XCTAssertEqual(restored?.url.path, "/Users/me")
        XCTAssertEqual(restored?.selectedItemURLs.map(\.path), [notes.path])
        XCTAssertEqual(restored?.scrollOffset, 240)
        XCTAssertFalse(restored?.scrollsSelectionIntoView ?? true)
        XCTAssertTrue(history.canGoForward)
        XCTAssertFalse(history.canGoBack)
    }

    func testForwardRestoresTheFolderYouLeft() {
        let history = history(at: "/Users/me")
        let project = url("/Users/me/Documents/Projects")
        history.navigate(to: NavigationSnapshot(
            url: project,
            selectedItemURLs: [url("/Users/me/Documents/Projects/Readme.txt")],
            scrollOffset: 80
        ))
        _ = history.goBack()

        let restored = history.goForward()

        XCTAssertEqual(restored?.url.path, project.path)
        XCTAssertEqual(restored?.scrollOffset, 80)
        XCTAssertEqual(restored?.selectedItemURLs.map(\.path), ["/Users/me/Documents/Projects/Readme.txt"])
        XCTAssertFalse(history.canGoForward)
    }

    func testUpSelectsTheFolderYouLeft() {
        let history = history(at: "/Users/me/Documents/Projects")

        let parent = history.goUp()

        XCTAssertEqual(parent?.url.path, "/Users/me/Documents")
        XCTAssertEqual(parent?.selectedItemURLs.map(\.path), ["/Users/me/Documents/Projects"])
        XCTAssertEqual(parent?.scrollsSelectionIntoView, true)
        XCTAssertTrue(history.canGoBack)

        let back = history.goBack()
        XCTAssertEqual(back?.url.path, "/Users/me/Documents/Projects")
    }

    func testUpAtRootDoesNothing() {
        let history = history(at: "/")

        XCTAssertNil(history.goUp())
        XCTAssertEqual(history.current.url.path, "/")
        XCTAssertFalse(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
    }

    func testBranchingClearsForwardStack() {
        let history = history(at: "/a")
        history.navigate(to: NavigationSnapshot(url: url("/a/b")))
        history.navigate(to: NavigationSnapshot(url: url("/a/b/c")))
        XCTAssertEqual(history.goBack()?.url.path, "/a/b")

        history.navigate(to: NavigationSnapshot(url: url("/a/b/d")))

        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.goBack()?.url.path, "/a/b")
        XCTAssertEqual(history.goBack()?.url.path, "/a")
        XCTAssertEqual(history.goForward()?.url.path, "/a/b")
        XCTAssertEqual(history.goForward()?.url.path, "/a/b/d")
        XCTAssertNil(history.goForward())
    }

    func testNavigateToSameLocationDoesNotPush() {
        let history = history(at: "/Users/me")
        history.navigate(to: NavigationSnapshot(url: url("/Users/me/Documents"), scrollOffset: 10))
        history.navigate(to: NavigationSnapshot(
            url: url("/Users/me/Documents"),
            selectedItemURLs: [url("/Users/me/Documents/A")],
            scrollOffset: 55
        ))

        XCTAssertFalse(history.canGoForward)
        XCTAssertEqual(history.goBack()?.url.path, "/Users/me")
        XCTAssertEqual(history.goForward()?.scrollOffset, 55)
        XCTAssertEqual(history.current.selectedItemURLs.map(\.path), ["/Users/me/Documents/A"])
    }

    func testMultipleBacksStopAtTheStart() {
        let history = history(at: "/a")
        history.navigate(to: NavigationSnapshot(url: url("/b")))
        history.navigate(to: NavigationSnapshot(url: url("/c")))
        XCTAssertNotNil(history.goBack())
        XCTAssertNotNil(history.goBack())
        XCTAssertNil(history.goBack())
        XCTAssertEqual(history.current.url.path, "/a")
    }
}
