import XCTest
import WayfinderCore

final class FolderNameFilterTests: XCTestCase {
    func testEmptyQueryKeepsEveryItem() {
        let items = [
            item("Notes.txt"),
            item("Projects", directory: true)
        ]
        XCTAssertEqual(FolderNameFilter.filter(items, query: "  ").map(\.name), ["Notes.txt", "Projects"])
    }

    func testFilterMatchesNameWithoutWalkingChildren() {
        let items = [
            item("Board Minutes.pdf"),
            item("Budget.xlsx"),
            item("Notes.txt")
        ]
        XCTAssertEqual(FolderNameFilter.filter(items, query: "bo").map(\.name), ["Board Minutes.pdf"])
        XCTAssertTrue(FolderNameFilter.matches("Résumé.pdf", query: "resume"))
        XCTAssertFalse(FolderNameFilter.matches("Notes.txt", query: "budget"))
    }

    private func item(_ name: String, directory: Bool = false) -> DirectoryItem {
        DirectoryItem(
            url: URL(fileURLWithPath: "/tmp/\(name)"),
            name: name,
            isDirectory: directory,
            kind: directory ? "Folder" : "Document"
        )
    }
}
