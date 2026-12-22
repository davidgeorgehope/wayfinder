import XCTest
import WayfinderCore

final class RealHomeDirectoryTests: XCTestCase {
    func testPasswordDirectoryBeatsSandboxContainer() {
        let url = RealHomeDirectory.resolve(
            environment: [:],
            passwordDirectory: "/Users/ada",
            sandboxHomePath: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            userName: "ada"
        )
        assertRealHome(url, "/Users/ada")
    }

    func testStripsContainerSuffixFromPasswordDirectory() {
        let url = RealHomeDirectory.resolve(
            environment: [:],
            passwordDirectory: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            sandboxHomePath: "/tmp/ignored",
            userName: "ada"
        )
        assertRealHome(url, "/Users/ada")
    }

    func testStripsTrailingSlashOnContainerHome() {
        let stripped = RealHomeDirectory.strippingSandboxContainer(
            "/Users/ada/Library/Containers/app.wayfinder.macos/Data/"
        )
        XCTAssertEqual(stripped, "/Users/ada")
        XCTAssertTrue(
            RealHomeDirectory.isSandboxContainerHome(
                "/Users/ada/Library/Containers/app.wayfinder.macos/Data"
            )
        )
        XCTAssertFalse(RealHomeDirectory.isSandboxContainerHome("/Users/ada"))
    }

    func testDoesNotTreatNestedContainerPathAsHome() {
        let nested = "/Users/ada/Library/Containers/app.wayfinder.macos/Data/Library"
        XCTAssertEqual(RealHomeDirectory.strippingSandboxContainer(nested), nested)
        XCTAssertTrue(RealHomeDirectory.isSandboxContainerHome(nested))
        let url = RealHomeDirectory.resolve(
            environment: [:],
            passwordDirectory: nested,
            sandboxHomePath: nested,
            userName: "ada"
        )
        assertRealHome(url, "/Users/ada")
    }

    func testFallsBackToStrippedSandboxHomeWhenPasswordDirectoryMissing() {
        let url = RealHomeDirectory.resolve(
            environment: [:],
            passwordDirectory: nil,
            sandboxHomePath: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            userName: "someone-else"
        )
        assertRealHome(url, "/Users/ada")
    }

    func testFallsBackToUserNameWhenBothSourcesAreUnusable() {
        let url = RealHomeDirectory.resolve(
            environment: [:],
            passwordDirectory: "",
            sandboxHomePath: "   ",
            userName: "ada"
        )
        assertRealHome(url, "/Users/ada")
    }

    func testEnvironmentOverrideWinsAndIsNotRewritten() {
        let url = RealHomeDirectory.resolve(
            environment: [RealHomeDirectory.environmentKey: "/tmp/wayfinder-home"],
            passwordDirectory: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            sandboxHomePath: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            userName: "ada"
        )
        XCTAssertTrue(
            url.path == "/tmp/wayfinder-home" || url.path == "/private/tmp/wayfinder-home",
            url.path
        )
        XCTAssertFalse(url.path.contains("/Library/Containers/"))
    }

    func testBlankEnvironmentOverrideFallsThrough() {
        let url = RealHomeDirectory.resolve(
            environment: [RealHomeDirectory.environmentKey: "  "],
            passwordDirectory: "/Users/ada",
            sandboxHomePath: "/Users/ada/Library/Containers/app.wayfinder.macos/Data",
            userName: "ada"
        )
        assertRealHome(url, "/Users/ada")
    }

    func testPlainHomePathIsUnchanged() {
        XCTAssertEqual(RealHomeDirectory.strippingSandboxContainer("/Users/ada"), "/Users/ada")
        XCTAssertEqual(
            RealHomeDirectory.strippingSandboxContainer("/Users/ada/Library/Application Support"),
            "/Users/ada/Library/Application Support"
        )
    }

    func testContainerRootDoesNotCoverTheRealHome() {
        let home = URL(fileURLWithPath: "/Users/ada")
        let container = URL(fileURLWithPath: "/Users/ada/Library/Containers/app.wayfinder.macos/Data")
        XCTAssertFalse(PathCoverage.covers(root: container, candidate: home))
        XCTAssertTrue(PathCoverage.covers(root: home, candidate: home.appendingPathComponent("Desktop")))
        XCTAssertTrue(PathCoverage.covers(root: home, candidate: home.appendingPathComponent("Documents")))
        XCTAssertTrue(PathCoverage.covers(root: home, candidate: home.appendingPathComponent("Downloads")))
        XCTAssertTrue(PathCoverage.covers(root: home, candidate: container))
    }

    func testLiveResolutionIsNotTheSandboxContainer() {
        let url = RealHomeDirectory.resolve()
        XCTAssertFalse(url.path.isEmpty)
        XCTAssertTrue(url.path.hasPrefix("/"))
        XCTAssertFalse(RealHomeDirectory.isSandboxContainerHome(url.path))
        XCTAssertFalse(url.path.contains("/Library/Containers/"))
    }

    private func assertRealHome(_ url: URL, _ path: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(
            url.path,
            URL(fileURLWithPath: path, isDirectory: true).canonicalForNavigation.path,
            file: file,
            line: line
        )
        XCTAssertFalse(url.path.contains("/Library/Containers/"), file: file, line: line)
        XCTAssertFalse(RealHomeDirectory.isSandboxContainerHome(url.path), file: file, line: line)
    }
}
