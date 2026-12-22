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

final class SunburstUITests: XCTestCase {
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

    func testToolbarTogglesSunburstDrillAndReturnsToList() {
        XCTAssertTrue(app.tables["fileList"].waitForExistence(timeout: 8))
        let modes = app.segmentedControls["toolbar.viewMode"]
        XCTAssertTrue(modes.waitForExistence(timeout: 8))
        let diskSpace = modes.buttons["Disk Space"]
        if diskSpace.waitForExistence(timeout: 2) {
            diskSpace.click()
        } else {
            modes.buttons.element(boundBy: 1).click()
        }

        let sunburst = app.groups["sunburst.view"]
        XCTAssertTrue(sunburst.waitForExistence(timeout: 8))
        XCTAssertFalse(app.tables["fileList"].isHittable)
        let center = app.staticTexts["sunburst.center"]
        XCTAssertTrue(center.waitForExistence(timeout: 8))
        let centerText = (center.value as? String) ?? center.label
        XCTAssertTrue(centerText.contains("WayfinderUITestHome"))

        let documents = app.buttons["sunburst.segment.Documents"]
        XCTAssertTrue(documents.waitForExistence(timeout: 8))
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: documents)
        XCTAssertEqual(XCTWaiter().wait(for: [hittable], timeout: 4), .completed)
        documents.click()
        XCTAssertTrue(app.buttons["breadcrumb.Documents"].waitForExistence(timeout: 8))
        let drilled = app.staticTexts["sunburst.center"]
        let showsDocuments = NSPredicate(block: { _, _ in
            let text = (drilled.value as? String) ?? drilled.label
            return text.contains("Documents")
        })
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: showsDocuments, object: nil)], timeout: 8), .completed)

        app.buttons["toolbar.up"].click()
        XCTAssertTrue(app.buttons["breadcrumb.Home"].waitForExistence(timeout: 8))

        let list = modes.buttons["List"]
        if list.waitForExistence(timeout: 2) {
            list.click()
        } else {
            modes.buttons.element(boundBy: 0).click()
        }
        let listTable = app.tables["fileList"]
        XCTAssertTrue(listTable.waitForExistence(timeout: 8))
        XCTAssertTrue(listTable.isHittable)
        XCTAssertTrue(listTable.staticTexts["Documents"].waitForExistence(timeout: 8))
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
