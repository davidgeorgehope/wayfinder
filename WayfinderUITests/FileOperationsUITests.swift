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
        XCTAssertTrue(contextItem("Open").waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(contextItem("Quick Look").exists)
        XCTAssertTrue(contextItem("Rename").exists)
        XCTAssertTrue(contextItem("Duplicate").exists)
        XCTAssertTrue(contextItem("Move to Trash").exists)
        XCTAssertTrue(contextItem("New Folder").exists)
        XCTAssertTrue(contextItem("Copy Path").exists)
        XCTAssertTrue(contextItem("Reveal in Finder").exists)
        XCTAssertFalse(contextItem("Open in Terminal").exists)
        app.typeKey(.escape, modifierFlags: [])

        rightClickEmptyListArea()
        XCTAssertTrue(contextItem("New Folder").waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertFalse(contextItem("Open in Terminal").exists)
        XCTAssertFalse(contextItem("Rename").exists)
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

    /// Menu-bar items such as Edit ▸ Rename stay in `app.menuItems`. Read the
    /// contextual menu that just opened instead.
    private func contextItem(_ title: String) -> XCUIElement {
        let menus = app.menus
        if menus.count > 0 {
            let item = menus.element(boundBy: menus.count - 1).menuItems[title]
            if item.exists { return item }
        }
        return app.menuItems[title]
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
