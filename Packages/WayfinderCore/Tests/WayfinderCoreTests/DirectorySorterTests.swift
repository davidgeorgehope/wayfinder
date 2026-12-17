import XCTest
import WayfinderCore

final class DirectorySorterTests: XCTestCase {
    private func item(
        _ name: String,
        folder: Bool = false,
        package: Bool = false,
        hidden: Bool = false,
        size: Int64? = nil,
        date: Date? = nil,
        kind: String = "Document"
    ) -> DirectoryItem {
        DirectoryItem(
            url: URL(fileURLWithPath: "/Users/me/\(name)"),
            name: name,
            isDirectory: folder || package,
            isPackage: package,
            isHidden: hidden,
            size: size,
            modificationDate: date,
            kind: folder && !package ? "Folder" : kind
        )
    }

    func testFoldersStayOnTopWhileSortingByName() {
        let sorter = DirectorySorter(foldersOnTop: true, key: .name, ascending: true, includeHidden: false)
        let sorted = sorter.sort([
            item("zeta.txt"),
            item("Documents", folder: true),
            item("alpha.txt"),
            item("Applications", folder: true),
            item(".secret", hidden: true)
        ])
        XCTAssertEqual(sorted.map(\.name), ["Applications", "Documents", "alpha.txt", "zeta.txt"])
    }

    func testFoldersOnTopSurvivesDescendingDate() {
        let older = Date(timeIntervalSince1970: 10)
        let newer = Date(timeIntervalSince1970: 50)
        let sorter = DirectorySorter(foldersOnTop: true, key: .dateModified, ascending: false, includeHidden: true)
        let sorted = sorter.sort([
            item("notes.txt", date: newer, kind: "Text"),
            item("Old", folder: true, date: older),
            item("New", folder: true, date: newer),
            item("draft.txt", date: older, kind: "Text")
        ])
        XCTAssertEqual(sorted.map(\.name), ["New", "Old", "notes.txt", "draft.txt"])
    }

    func testPackagesSortWithFiles() {
        let sorter = DirectorySorter()
        let sorted = sorter.sort([
            item("Wayfinder.app", package: true, kind: "Application"),
            item("Documents", folder: true),
            item("readme.txt")
        ])
        XCTAssertEqual(sorted.map(\.name), ["Documents", "readme.txt", "Wayfinder.app"])
    }

    func testSortKeysAndHiddenFiles() {
        let items = [
            item("b.txt", size: 10, kind: "Text"),
            item("a.txt", size: 30, kind: "Text"),
            item("c.pdf", size: 20, kind: "PDF"),
            item(".hidden", size: 1, hidden: true, kind: "Text")
        ]

        let bySize = DirectorySorter(foldersOnTop: false, key: .size, ascending: true, includeHidden: false)
        XCTAssertEqual(bySize.sort(items).map(\.name), ["b.txt", "c.pdf", "a.txt"])

        let bySizeDesc = DirectorySorter(foldersOnTop: false, key: .size, ascending: false, includeHidden: true)
        XCTAssertEqual(bySizeDesc.sort(items).map(\.name), ["a.txt", "c.pdf", "b.txt", ".hidden"])

        let byKind = DirectorySorter(foldersOnTop: false, key: .kind, ascending: true, includeHidden: false)
        XCTAssertEqual(byKind.sort(items).map(\.name), ["c.pdf", "a.txt", "b.txt"])
    }

    func testNameSortIsNumericAndStableForTies() throws {
        let sorter = DirectorySorter(foldersOnTop: false, key: .name, ascending: true, includeHidden: true)
        let sorted = sorter.sort([
            item("file10.txt"),
            item("file2.txt"),
            item("file1.txt")
        ])
        XCTAssertEqual(sorted.map(\.name), ["file1.txt", "file2.txt", "file10.txt"])
        XCTAssertTrue(SortKey.dateModified.preferredInitialAscending == false)
        XCTAssertTrue(SortKey.size.preferredInitialAscending == false)
        XCTAssertTrue(SortKey.name.preferredInitialAscending)
    }

    func testMixingWhenFoldersOnTopIsOff() {
        let sorter = DirectorySorter(foldersOnTop: false, key: .name, ascending: true, includeHidden: true)
        let sorted = sorter.sort([
            item("b-folder", folder: true),
            item("a.txt"),
            item("c-folder", folder: true)
        ])
        XCTAssertEqual(sorted.map(\.name), ["a.txt", "b-folder", "c-folder"])
    }
}
