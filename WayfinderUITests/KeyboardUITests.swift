import XCTest

final class KeyboardUITests: XCTestCase {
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

    func testReturnEntersFoldersAndDoesNotRename() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        row("Documents").click()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8), "Return should enter the selected folder. \(app.debugDescription)")
        XCTAssertFalse(renameField().exists)

        row("Notes.txt").click()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertFalse(renameField().waitForExistence(timeout: 1), "Return should open the file, not start rename")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 4))
    }

    func testF2RenamesWithTheStemSelected() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey(.F2, modifierFlags: [])

        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), "F2 should start inline rename. \(app.debugDescription)")
        XCTAssertEqual(rename.label, "Notes.txt")
        XCTAssertTrue(waitForRenameSelection("Notes", timeout: 4), "F2 should select the stem and leave the extension. selection=\(renameSelection())")

        // Typing replaces the selection. A stem-only selection keeps ".txt".
        app.typeText("Memo")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitForAbsence(renameField(), timeout: 4), "Return should commit the rename and close the name field")
        XCTAssertTrue(row("Memo.txt").waitForExistence(timeout: 8), app.debugDescription)
        // Reload after rename is async, so wait for the old name to leave the list.
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 4), "Notes.txt should be gone after the stem rename")
        XCTAssertFalse(row("Memo").exists)
    }

    func testReturnKeySettingSwitchesReturnToRenameAndBack() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        setReturnKeyBehavior("Rename")

        row("Documents").click()
        app.typeKey(.return, modifierFlags: [])
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), "Return should rename when Settings says so. \(app.debugDescription)")
        XCTAssertEqual(rename.label, "Documents")
        XCTAssertFalse(row("Notes.txt").exists, "Return-as-rename must not enter the folder")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForAbsence(renameField(), timeout: 4))

        setReturnKeyBehavior("Open")
        row("Documents").click()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8), "Return should open again after switching the setting back. \(app.debugDescription)")
        XCTAssertFalse(renameField().exists)
    }

    func testEditMenuRenameWorksWithoutTheFRow() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        row("Documents").click()
        let edit = app.menuBars.menuBarItems["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        edit.click()
        let renameItem = app.menuItems["Rename"]
        XCTAssertTrue(renameItem.waitForExistence(timeout: 4), app.debugDescription)
        renameItem.click()
        XCTAssertTrue(renameField().waitForExistence(timeout: 8), "Edit ▸ Rename should start inline rename without F2")
        app.typeKey(.escape, modifierFlags: [])
    }

    private func setReturnKeyBehavior(_ title: String) {
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6), app.debugDescription)
        let choice = returnKeyChoice(title, in: settings)
        XCTAssertTrue(choice.waitForExistence(timeout: 4), app.debugDescription)
        choice.click()
        // Close Settings, then wait for the file list. The main window stays open,
        // but its accessibility name is "Wayfinder – Home", not "Wayfinder".
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(settings, timeout: 4), app.debugDescription)
        XCTAssertTrue(app.tables["fileList"].waitForExistence(timeout: 4), app.debugDescription)
        app.tables["fileList"].click()
    }

    private func returnKeyChoice(_ title: String, in settings: XCUIElement) -> XCUIElement {
        let radio = settings.radioButtons[title]
        if radio.exists { return radio }
        let button = settings.buttons[title]
        if button.exists { return button }
        return settings.descendants(matching: .any)[title]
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

    private func renameSelection() -> String {
        let probe = app.descendants(matching: .any)["fileList.renameSelection"]
        return (probe.value as? String) ?? ""
    }

    /// The list publishes the inline-rename selection so the test can see the stem.
    private func waitForRenameSelection(_ expected: String, timeout: TimeInterval) -> Bool {
        let probe = app.descendants(matching: .any)["fileList.renameSelection"]
        guard probe.waitForExistence(timeout: timeout) else { return false }
        let matched = NSPredicate { evaluated, _ in
            guard let element = evaluated as? XCUIElement else { return false }
            return ((element.value as? String) ?? "") == expected
        }
        let expectation = XCTNSPredicateExpectation(predicate: matched, object: probe)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
