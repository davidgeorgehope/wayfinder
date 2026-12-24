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
        XCTAssertTrue(row("untitled folder").waitForExistence(timeout: 8))
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 4), app.debugDescription)
        rename.click()
        rename.typeText("Inbox")
        app.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(row("Inbox").waitForExistence(timeout: 8))
        XCTAssertFalse(row("untitled folder").exists)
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
        XCTAssertTrue(app.menuItems["Open"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(app.menuItems["Quick Look"].exists)
        XCTAssertTrue(app.menuItems["Rename"].exists)
        XCTAssertTrue(app.menuItems["Duplicate"].exists)
        XCTAssertTrue(app.menuItems["Move to Trash"].exists)
        XCTAssertTrue(app.menuItems["New Folder"].exists)
        XCTAssertTrue(app.menuItems["Copy Path"].exists)
        XCTAssertTrue(app.menuItems["Reveal in Finder"].exists)
        XCTAssertFalse(app.menuItems["Open in Terminal"].exists)
        app.typeKey(.escape, modifierFlags: [])

        let table = app.tables["fileList"]
        table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).rightClick()
        XCTAssertTrue(app.menuItems["New Folder"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertFalse(app.menuItems["Open in Terminal"].exists)
        XCTAssertFalse(app.menuItems["Rename"].exists)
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

    private func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
