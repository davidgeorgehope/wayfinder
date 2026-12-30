import XCTest

final class ViewSettingsUITests: XCTestCase {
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

    func testFoldersSitAboveFilesByDefaultInListView() {
        openFolder("Documents")
        XCTAssertTrue(row("Projects").waitForExistence(timeout: 8))
        XCTAssertTrue(row("Notes.txt").exists)
        XCTAssertEqual(listOrder(), "Projects,Notes.txt", "Folders should stay above files by default. \(app.debugDescription)")
        XCTAssertLessThan(row("Projects").frame.minY, row("Notes.txt").frame.minY)

        openFolderFromHome("Downloads")
        XCTAssertTrue(row("Inbox").waitForExistence(timeout: 8))
        XCTAssertEqual(listOrder(), "Inbox,Archive.zip")
        XCTAssertLessThan(row("Inbox").frame.minY, row("Archive.zip").frame.minY)
    }

    func testChangingTheDefaultViewAppliesUntilAFolderKeepsItsOwn() {
        openFolder("Documents")
        XCTAssertTrue(waitForOrder("Projects,Notes.txt", timeout: 8), listOrder())

        chooseViewMenu("Folders on Top")
        XCTAssertTrue(waitForOrder("Notes.txt,Projects", timeout: 8), "Turning folders on top off should mix by name. \(listOrder())")

        openFolderFromHome("Downloads")
        XCTAssertTrue(waitForOrder("Archive.zip,Inbox", timeout: 8), "The default should apply in Downloads too. \(listOrder())")

        chooseViewMenu("Folders on Top")
        XCTAssertTrue(waitForOrder("Inbox,Archive.zip", timeout: 8), listOrder())

        openFolderFromHome("Documents")
        chooseViewMenu("Folders on Top")
        XCTAssertTrue(waitForOrder("Notes.txt,Projects", timeout: 8), listOrder())
        chooseViewMenu("Remember This Folder's View")

        button("toolbar.home").click()
        XCTAssertTrue(row("Downloads").waitForExistence(timeout: 8))
        chooseViewMenu("Folders on Top")

        openFolder("Downloads")
        XCTAssertTrue(waitForOrder("Inbox,Archive.zip", timeout: 8), "Downloads has no override, so turning the default back on should apply there. \(listOrder())")

        openFolderFromHome("Documents")
        XCTAssertTrue(waitForOrder("Notes.txt,Projects", timeout: 8), "Documents kept its own view. \(listOrder())")
    }

    func testSettingsShowsFoldersOnTopAndResetAllFolderViews() {
        openFolder("Documents")
        chooseViewMenu("Folders on Top")
        XCTAssertTrue(waitForOrder("Notes.txt,Projects", timeout: 8), listOrder())
        chooseViewMenu("Remember This Folder's View")

        openSettings()
        let settings = app.windows["Settings"]
        XCTAssertTrue(foldersOnTopControl(in: settings).waitForExistence(timeout: 4), app.debugDescription)
        let reset = resetButton(in: settings)
        XCTAssertTrue(reset.waitForExistence(timeout: 4), app.debugDescription)
        reset.click()
        let confirm = app.buttons["Reset"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 4), "Reset all folder views should ask for confirmation. \(app.debugDescription)")
        confirm.click()
        XCTAssertTrue(
            settings.descendants(matching: .any)["settings.resetFolderViews.feedback"].waitForExistence(timeout: 4)
                || settings.staticTexts["Folder views were reset."].waitForExistence(timeout: 2),
            app.debugDescription
        )
        closeSettings()

        XCTAssertTrue(waitForOrder("Projects,Notes.txt", timeout: 8), "Reset should restore folders on top. \(listOrder())")
    }

    func testFolderOverrideSurvivesRelaunch() {
        openFolder("Documents")
        XCTAssertTrue(waitForOrder("Projects,Notes.txt", timeout: 8), listOrder())
        // Remember first. Toggling Folders on Top before an override exists
        // edits the global default, which would also change Downloads.
        chooseViewMenu("Remember This Folder's View")
        chooseViewMenu("Folders on Top")
        XCTAssertTrue(waitForOrder("Notes.txt,Projects", timeout: 8), listOrder())

        openFolderFromHome("Downloads")
        XCTAssertTrue(waitForOrder("Inbox,Archive.zip", timeout: 8), "Downloads has no override, so the default should stay folders on top. \(listOrder())")

        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--keep-view-settings"]
        app.launch()

        openFolder("Documents")
        XCTAssertTrue(waitForOrder("Notes.txt,Projects", timeout: 8), "The remembered Documents view should survive relaunch. \(listOrder())")

        openFolderFromHome("Downloads")
        XCTAssertTrue(waitForOrder("Inbox,Archive.zip", timeout: 8), "Downloads should still use the default after relaunch. \(listOrder())")
    }

    private func openFolder(_ name: String) {
        let item = row(name)
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        item.doubleClick()
    }

    private func openFolderFromHome(_ name: String) {
        button("toolbar.home").click()
        XCTAssertTrue(row(name).waitForExistence(timeout: 8))
        openFolder(name)
    }

    private func row(_ name: String) -> XCUIElement {
        app.tables["fileList"].staticTexts[name]
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons[identifier]
    }

    private func listOrder() -> String {
        let probe = app.descendants(matching: .any)["fileList.order"]
        return (probe.value as? String) ?? ""
    }

    private func waitForOrder(_ expected: String, timeout: TimeInterval) -> Bool {
        let probe = app.descendants(matching: .any)["fileList.order"]
        guard probe.waitForExistence(timeout: timeout) else { return false }
        let matched = NSPredicate { evaluated, _ in
            guard let element = evaluated as? XCUIElement else { return false }
            return ((element.value as? String) ?? "") == expected
        }
        let expectation = XCTNSPredicateExpectation(predicate: matched, object: probe)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func chooseViewMenu(_ title: String) {
        let view = app.menuBars.menuBarItems["View"]
        XCTAssertTrue(view.waitForExistence(timeout: 4), app.debugDescription)
        view.click()
        let item = app.menuItems[title]
        XCTAssertTrue(item.waitForExistence(timeout: 4), "Missing View ▸ \(title). \(app.debugDescription)")
        item.click()
    }

    private func openSettings() {
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.windows["Settings"].waitForExistence(timeout: 6), app.debugDescription)
    }

    private func closeSettings() {
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(app.windows["Settings"], timeout: 4), app.debugDescription)
        XCTAssertTrue(app.tables["fileList"].waitForExistence(timeout: 4), app.debugDescription)
        app.tables["fileList"].click()
    }

    private func foldersOnTopControl(in settings: XCUIElement) -> XCUIElement {
        let identified = settings.descendants(matching: .any)["settings.foldersOnTop"]
        if identified.exists { return identified }
        let checkbox = settings.checkBoxes["Folders on top"]
        if checkbox.exists { return checkbox }
        return settings.switches["Folders on top"]
    }

    private func resetButton(in settings: XCUIElement) -> XCUIElement {
        let identified = settings.buttons["settings.resetFolderViews"]
        if identified.exists { return identified }
        let byTitle = settings.buttons["Reset all folder views"]
        if byTitle.exists { return byTitle }
        return settings.descendants(matching: .any)["Reset all folder views"]
    }

    private func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
