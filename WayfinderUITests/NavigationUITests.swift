import XCTest

final class NavigationUITests: XCTestCase {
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

    func testLaunchShowsHomeAndNavigationControls() {
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(button("toolbar.home").waitForExistence(timeout: 8))
        XCTAssertTrue(button("toolbar.back").exists)
        XCTAssertTrue(button("toolbar.forward").exists)
        XCTAssertTrue(button("toolbar.up").exists)
        XCTAssertFalse(button("toolbar.back").isEnabled)
        XCTAssertFalse(button("toolbar.forward").isEnabled)
        XCTAssertTrue(button("toolbar.home").isEnabled)
        XCTAssertTrue(button("breadcrumb.Home").waitForExistence(timeout: 8))
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        XCTAssertTrue(row("Downloads").exists)
        XCTAssertTrue(row("Desktop").exists)
    }

    func testBreadcrumbClickReturnsHome() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        button("breadcrumb.Home").click()
        XCTAssertTrue(row("Downloads").waitForExistence(timeout: 8))
        XCTAssertFalse(row("Notes.txt").exists)
    }

    func testCommandLEditsThePathAndEscapeCancels() {
        let field = editPath()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("~/Downloads")
        field.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))

        let editing = editPath()
        editing.typeKey("a", modifierFlags: .command)
        editing.typeText("~/nope")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(app.textFields["path.field"].exists)
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
    }

    func testBackForwardUpAndHome() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(button("toolbar.back").isEnabled)

        button("toolbar.back").click()
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        XCTAssertTrue(button("toolbar.forward").isEnabled)

        button("toolbar.forward").click()
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))

        button("toolbar.up").click()
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        XCTAssertTrue(button("breadcrumb.Home").waitForExistence(timeout: 8))

        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        button("toolbar.home").click()
        XCTAssertTrue(row("Desktop").waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["sidebar.Home"].waitForExistence(timeout: 2))
    }

    private func openFolder(_ name: String) {
        let item = row(name)
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        item.doubleClick()
    }

    private func editPath() -> XCUIElement {
        app.typeKey("l", modifierFlags: .command)
        let field = app.textFields["path.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        return field
    }

    private func row(_ name: String) -> XCUIElement {
        app.tables["fileList"].staticTexts[name]
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons[identifier]
    }
}

final class GrantAccessUITests: XCTestCase {
    func testFreshLaunchAsksForFolderAccess() {
        let app = XCUIApplication()
        app.launchArguments = ["--fresh-access"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["grant.access"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["toolbar.home"].exists)
        app.terminate()
    }
}
