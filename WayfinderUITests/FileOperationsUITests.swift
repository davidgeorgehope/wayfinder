import XCTest

final class FileOperationsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app.terminate()
        app = nil
    }

    func testNewFolderAndInlineRename() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        app.typeKey("n", modifierFlags: [.command, .shift])
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertEqual(rename.label, "untitled folder")
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("Inbox")
        app.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(row("Inbox").waitForExistence(timeout: 8))
        XCTAssertFalse(renameField().exists)
    }

    func testTrashAndUndoRestoreTheFile() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))
    }

    func testContextMenuOnRowAndEmptyArea() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        row("Documents").rightClick()
        let rowMenu = contextMenu()
        XCTAssertTrue(rowMenu.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(rowMenu.menuItems["Open"].exists)
        XCTAssertTrue(rowMenu.menuItems["Open With"].exists)
        XCTAssertTrue(rowMenu.menuItems["Quick Look"].exists)
        XCTAssertTrue(rowMenu.menuItems["Rename"].exists)
        XCTAssertTrue(rowMenu.menuItems["Duplicate"].exists)
        XCTAssertTrue(rowMenu.menuItems["Move to Trash"].exists)
        XCTAssertTrue(rowMenu.menuItems["New Folder"].exists)
        XCTAssertTrue(rowMenu.menuItems["Copy Path"].exists)
        XCTAssertTrue(rowMenu.menuItems["Reveal in Finder"].exists)
        XCTAssertFalse(rowMenu.menuItems["Open in Terminal"].exists)
        app.typeKey(.escape, modifierFlags: [])

        rightClickEmptyListArea()
        let emptyMenu = contextMenu()
        XCTAssertTrue(emptyMenu.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(emptyMenu.menuItems["New Folder"].exists)
        XCTAssertFalse(emptyMenu.menuItems["Open in Terminal"].exists)
        XCTAssertFalse(emptyMenu.menuItems["Rename"].exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    private func openFolder(_ name: String) {
        let item = row(name)
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        item.doubleClick()
    }

    private func row(_ name: String) -> XCUIElement {
        app.tables["fileList"].staticTexts[name]
    }

    private func renameField() -> XCUIElement {
        let field = app.textFields["fileList.rename"]
        if field.exists { return field }
        return app.descendants(matching: .any)["fileList.rename"]
    }

    /// The open contextual menu is attached to the window. Menu-bar menus live
    /// under the menu bar, so this query does not see Edit ▸ Rename.
    private func contextMenu() -> XCUIElement {
        app.windows.firstMatch.menus.firstMatch
    }

    private func rightClickEmptyListArea() {
        let table = app.tables["fileList"]
        let last = row("Downloads")
        if last.exists {
            last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 3.5)).rightClick()
            return
        }
        table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).rightClick()
    }

    private func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
