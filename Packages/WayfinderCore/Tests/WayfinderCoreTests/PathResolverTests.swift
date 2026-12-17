import XCTest
import WayfinderCore

final class PathResolverTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/me")
    private var resolver: PathResolver!

    override func setUp() {
        super.setUp()
        resolver = PathResolver(homeDirectory: home)
    }

    func testTildeExpansionAndRelativePaths() {
        XCTAssertTrue(resolver.resolve("~", relativeTo: home).representsSameLocation(as: home))
        XCTAssertTrue(
            resolver.resolve("~/Downloads", relativeTo: home)
                .representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Downloads"))
        )
        XCTAssertTrue(
            resolver.resolve("Projects", relativeTo: URL(fileURLWithPath: "/Users/me/Documents"))
                .representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Documents/Projects"))
        )
        XCTAssertTrue(
            resolver.resolve("/Applications", relativeTo: home)
                .representsSameLocation(as: URL(fileURLWithPath: "/Applications"))
        )
        XCTAssertTrue(
            resolver.resolve("   ", relativeTo: home).representsSameLocation(as: home)
        )
        XCTAssertTrue(
            resolver.resolve("../Desktop", relativeTo: URL(fileURLWithPath: "/Users/me/Documents"))
                .representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Desktop"))
        )
    }

    func testEditablePathUsesTildeInsideHome() {
        XCTAssertEqual(resolver.editablePath(for: home), "~")
        XCTAssertEqual(
            resolver.editablePath(for: URL(fileURLWithPath: "/Users/me/Downloads")),
            "~/Downloads"
        )
        XCTAssertEqual(
            resolver.editablePath(for: URL(fileURLWithPath: "/Applications/Utilities")),
            "/Applications/Utilities"
        )
    }

    func testBreadcrumbSegments() {
        let homeSegments = resolver.breadcrumbSegments(for: home)
        XCTAssertEqual(homeSegments.map(\.title), ["Home"])
        XCTAssertTrue(homeSegments[0].url.representsSameLocation(as: home))

        let nested = resolver.breadcrumbSegments(for: URL(fileURLWithPath: "/Users/me/Documents/Reports"))
        XCTAssertEqual(nested.map(\.title), ["Home", "Documents", "Reports"])
        XCTAssertTrue(nested[1].url.representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Documents")))
        XCTAssertTrue(nested[2].url.representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Documents/Reports")))

        let applications = resolver.breadcrumbSegments(for: URL(fileURLWithPath: "/Applications/Utilities"))
        XCTAssertEqual(applications.map(\.title), ["Macintosh HD", "Applications", "Utilities"])
        XCTAssertEqual(applications[0].url.path, "/")

        let volume = resolver.breadcrumbSegments(for: URL(fileURLWithPath: "/Volumes/Backup/Photos"))
        XCTAssertEqual(volume.map(\.title), ["Backup", "Photos"])
        XCTAssertTrue(volume[0].url.representsSameLocation(as: URL(fileURLWithPath: "/Volumes/Backup")))
    }

    func testTabCompletion() {
        let names = ["Documents", "Downloads", "Desktop"]
        let unique = resolver.complete(partial: "Dow", preservedPrefix: "~/", candidateNames: names)
        XCTAssertEqual(unique.text, "~/Downloads/")
        XCTAssertEqual(unique.matches, ["Downloads"])

        let shared = resolver.complete(partial: "Do", preservedPrefix: "~/", candidateNames: names)
        XCTAssertEqual(shared.text, "~/Do")
        XCTAssertEqual(shared.matches, ["Documents", "Downloads"])

        let insensitive = resolver.complete(partial: "doc", preservedPrefix: "~/", candidateNames: names)
        XCTAssertEqual(insensitive.text, "~/Documents/")

        let none = resolver.complete(partial: "Zed", preservedPrefix: "~/", candidateNames: names)
        XCTAssertEqual(none.text, "~/Zed")
        XCTAssertTrue(none.matches.isEmpty)

        let listAll = resolver.complete(partial: "", preservedPrefix: "~/Documents/", candidateNames: ["Projects", "Reports"])
        XCTAssertEqual(listAll.text, "~/Documents/")
        XCTAssertEqual(listAll.matches, ["Projects", "Reports"])
    }

    func testCompletionQueryPreservesTilde() {
        let query = resolver.completionQuery("~/Documents/Pro", relativeTo: home)
        XCTAssertEqual(query.partial, "Pro")
        XCTAssertEqual(query.preservedPrefix, "~/Documents/")
        XCTAssertTrue(query.directory.representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Documents")))

        let tilde = resolver.completionQuery("~", relativeTo: home)
        XCTAssertEqual(tilde.normalizedInput, "~/")
        XCTAssertEqual(tilde.partial, "")
        XCTAssertTrue(tilde.directory.representsSameLocation(as: home))

        let relative = resolver.completionQuery("Pro", relativeTo: URL(fileURLWithPath: "/Users/me/Documents"))
        XCTAssertEqual(relative.partial, "Pro")
        XCTAssertEqual(relative.preservedPrefix, "")
        XCTAssertTrue(relative.directory.representsSameLocation(as: URL(fileURLWithPath: "/Users/me/Documents")))
    }

    func testCoverageDoesNotConfusePrefixes() {
        let home = URL(fileURLWithPath: "/Users/me")
        XCTAssertTrue(PathCoverage.covers(root: home, candidate: URL(fileURLWithPath: "/Users/me/Documents")))
        XCTAssertTrue(PathCoverage.covers(root: home, candidate: home))
        XCTAssertFalse(PathCoverage.covers(root: home, candidate: URL(fileURLWithPath: "/Users/me2")))
        XCTAssertFalse(PathCoverage.covers(root: home, candidate: URL(fileURLWithPath: "/Users/me2/Documents")))
        XCTAssertTrue(PathCoverage.covers(root: URL(fileURLWithPath: "/"), candidate: URL(fileURLWithPath: "/Applications")))
    }
}
