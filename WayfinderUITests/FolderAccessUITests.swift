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
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.folderAccess"].waitForExistence(timeout: 4)
                || settings.staticTexts["Folder Access"].waitForExistence(timeout: 2),
            app.debugDescription
        )
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.folderAccess.empty"].waitForExistence(timeout: 4)
                || settings.staticTexts["No folders granted yet. Grant Home to open Desktop, Documents, and Downloads."].exists,
            app.debugDescription
        )
        let grantAnother = settings.buttons["settings.folderAccess.grantAnother"].exists
            ? settings.buttons["settings.folderAccess.grantAnother"]
            : settings.buttons["Grant Another Folder…"]
        XCTAssertTrue(grantAnother.waitForExistence(timeout: 4), app.debugDescription)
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
        let grantAnother = settings.buttons["Grant Another Folder…"]
        XCTAssertTrue(grantAnother.waitForExistence(timeout: 4), app.debugDescription)
        app.terminate()
    }
}
