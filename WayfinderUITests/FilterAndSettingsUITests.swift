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
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        app.typeKey("f", modifierFlags: .command)
        let filter = app.searchFields["fileList.filter"].exists
            ? app.searchFields["fileList.filter"]
            : app.textFields["fileList.filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 4), "⌘F should open the current-folder filter.")
        filter.typeText("Down")
        XCTAssertTrue(row("Downloads").waitForExistence(timeout: 4))
        XCTAssertFalse(row("Documents").exists, "The filter should hide names that do not match")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 4), "Escape should clear the filter.")
        XCTAssertTrue(row("Downloads").exists)
    }

    func testSettingsShowsShortcutPaneIncludingRename() {
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        let shortcuts = settingsPane("shortcuts", title: "Shortcuts", in: settings)
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 4), "Settings should show a Shortcuts pane.")
        shortcuts.click()
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.shortcut.rename"].waitForExistence(timeout: 4)
                || settings.staticTexts["F2"].waitForExistence(timeout: 2),
            "Rename should be remappable and default to F2."
        )
        XCTAssertTrue(
            settings.buttons["settings.shortcut.reset"].waitForExistence(timeout: 2)
                || settings.buttons["Reset Shortcuts"].exists
        )
    }

    private func row(_ name: String) -> XCUIElement {
        app.tables["fileList"].staticTexts[name]
    }

    private func settingsPane(_ pane: String, title: String, in settings: XCUIElement) -> XCUIElement {
        let identified = settings.descendants(matching: .any)["settings.pane.\(pane)"]
        if identified.exists { return identified }
        let radio = settings.radioButtons[title]
        if radio.exists { return radio }
        let button = settings.buttons[title]
        if button.exists { return button }
        return settings.descendants(matching: .any)[title]
    }
}
