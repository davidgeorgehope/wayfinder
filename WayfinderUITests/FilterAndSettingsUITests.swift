import XCTest

final class FilterAndSettingsUITests: XCTestCase {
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

    func testCommandFFiltersTheCurrentFolderAndEscapeClears() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8), app.debugDescription)
        app.typeKey("f", modifierFlags: .command)
        let filter = app.searchFields["fileList.filter"].exists
            ? app.searchFields["fileList.filter"]
            : app.textFields["fileList.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 4), "⌘F should open the current-folder filter. \(app.debugDescription)")
        filter.typeText("Down")
        XCTAssertTrue(row("Downloads").waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertFalse(row("Documents").exists, "The filter should hide names that do not match")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 4), "Escape should clear the filter. \(app.debugDescription)")
        XCTAssertTrue(row("Downloads").exists)
    }

    func testSettingsShowsShortcutPaneIncludingRename() {
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6), app.debugDescription)
        let shortcuts = settings.buttons["Shortcuts"]
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 4), app.debugDescription)
        shortcuts.click()
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.shortcut.rename"].waitForExistence(timeout: 4)
                || settings.staticTexts["F2"].waitForExistence(timeout: 2),
            "Rename should be remappable and default to F2. \(app.debugDescription)"
        )
        XCTAssertTrue(settings.buttons["settings.shortcut.reset"].exists || settings.buttons["Reset navigation shortcuts"].exists)
    }

    private func row(_ name: String) -> XCUIElement {
        app.tables["fileList"].staticTexts[name]
    }
}
