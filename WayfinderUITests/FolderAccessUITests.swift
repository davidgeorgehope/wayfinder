import XCTest

final class FolderAccessUITests: XCTestCase {
    func testFreshLaunchShowsHomeGrantOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["--fresh-access"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
        let grant = app.buttons["grant.access"]
        XCTAssertTrue(grant.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertEqual(grant.label, "Grant access to your Home folder")
        XCTAssertTrue(app.staticTexts["grant.title"].waitForExistence(timeout: 4) || app.staticTexts["Allow Wayfinder to open your Home folder"].exists)
        app.terminate()
    }

    func testSettingsListsFolderAccessAndGrantAnotherFolder() {
        let app = XCUIApplication()
        app.launchArguments = ["--fresh-access"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6), app.debugDescription)
        openSettingsPane("Folder Access", in: settings)
        let grantAnother = settings.buttons["settings.folderAccess.grantAnother"].exists
            ? settings.buttons["settings.folderAccess.grantAnother"]
            : settings.buttons["Grant Another Folder…"]
        XCTAssertTrue(grantAnother.waitForExistence(timeout: 4), settings.debugDescription)
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.folderAccess.empty"].waitForExistence(timeout: 4)
                || settings.staticTexts["No folders granted yet. Grant Home to open Desktop, Documents, and Downloads."].exists,
            settings.debugDescription
        )
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.folderAccess"].exists
                || settings.staticTexts["Folder Access"].exists,
            settings.debugDescription
        )
        XCTAssertFalse(settings.buttons["settings.folderAccess.revoke"].exists)
        app.terminate()
    }

    func testUITestingFixtureSettingsStillShowsFolderAccessSection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(settings.buttons["Reset all folder views"].waitForExistence(timeout: 4) || settings.buttons["settings.resetFolderViews"].exists)
        openSettingsPane("Folder Access", in: settings)
        let grantAnother = settings.buttons["settings.folderAccess.grantAnother"].exists
            ? settings.buttons["settings.folderAccess.grantAnother"]
            : settings.buttons["Grant Another Folder…"]
        XCTAssertTrue(grantAnother.waitForExistence(timeout: 4), settings.debugDescription)
        app.terminate()
    }

    private func openSettingsPane(_ title: String, in settings: XCUIElement) {
        let paneID: String
        switch title {
        case "Folder Access": paneID = "settings.pane.folderAccess"
        case "Shortcuts": paneID = "settings.pane.shortcuts"
        default: paneID = "settings.pane.general"
        }
        let identified = settings.descendants(matching: .any)[paneID]
        if identified.waitForExistence(timeout: 2) {
            identified.click()
            return
        }
        let radio = settings.radioButtons[title]
        if radio.waitForExistence(timeout: 2) {
            radio.click()
            return
        }
        let button = settings.buttons[title]
        if button.exists {
            button.click()
            return
        }
        settings.descendants(matching: .any)[title].click()
    }
}
