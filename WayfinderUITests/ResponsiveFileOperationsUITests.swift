import XCTest

/// Slow or hung file operations must leave the window usable.
/// `--hang-file-operations` stalls rename, duplicate, trash, and paste until Cancel.
final class ResponsiveFileOperationsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    func testHungDuplicateLeavesHomeResponsiveAndCancelStopsIt() {
        launch(["--ui-testing", "--hang-file-operations"])
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("d", modifierFlags: .command)

        let cancel = app.buttons["fileOperation.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4), "A stalled duplicate should show Cancel. \(app.debugDescription)")
        XCTAssertTrue(app.buttons["toolbar.home"].isHittable, "Home must stay clickable while a volume is stalled")
        app.buttons["toolbar.home"].click()
        XCTAssertTrue(row("Downloads").waitForExistence(timeout: 4), "The window froze during a hung duplicate. \(app.debugDescription)")

        cancel.click()
        XCTAssertTrue(waitForAbsence(cancel, timeout: 4))

        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertFalse(row("Notes copy.txt").waitForExistence(timeout: 2))
    }

    func testSlowCopyShowsProgressAndFinishes() {
        launch(["--ui-testing", "--slow-file-operations"])
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("c", modifierFlags: .command)
        button("toolbar.home").click()
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        app.typeKey("v", modifierFlags: .command)

        let progress = app.descendants(matching: .any)["fileOperation.progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 4), "A long copy should show progress. \(app.debugDescription)")
        XCTAssertTrue(app.buttons["fileOperation.cancel"].exists)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForAbsence(app.buttons["fileOperation.cancel"], timeout: 4))
    }

    func testPermissionDeniedIsShownInTheUI() {
        launch(["--ui-testing", "--file-operation-permission-denied"])
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(alertText(containing: "permission").waitForExistence(timeout: 8), app.debugDescription)
        dismissAlert()
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
    }

    func testVolumeGoneIsShownInTheUI() {
        launch(["--ui-testing", "--file-operation-volume-gone"])
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(alertText(containing: "no longer available").waitForExistence(timeout: 8), app.debugDescription)
        dismissAlert()
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
    }

    func testCancelledCopyDismissesTheProgressBanner() {
        launch(["--ui-testing", "--slow-chunk-copy"])
        openFolder("CopyLab")
        XCTAssertTrue(row("Source").waitForExistence(timeout: 8))
        openFolder("Source")
        XCTAssertTrue(row("Payload.bin").waitForExistence(timeout: 8))
        row("Payload.bin").click()
        app.typeKey("c", modifierFlags: .command)
        button("toolbar.up").click()
        XCTAssertTrue(row("Destination").waitForExistence(timeout: 8))
        openFolder("Destination")
        app.typeKey("v", modifierFlags: .command)

        let cancel = app.buttons["fileOperation.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 6), "A long copy should show Cancel. \(app.debugDescription)")
        cancel.click()
        XCTAssertTrue(waitForAbsence(cancel, timeout: 4), "Cancel should dismiss the progress banner. \(app.debugDescription)")
        XCTAssertTrue(waitForAbsence(app.descendants(matching: .any)["fileOperation.banner"], timeout: 2))
        XCTAssertTrue(waitForAbsence(row("Payload.bin"), timeout: 8), "Cancel should remove the partial destination file")

        button("toolbar.up").click()
        openFolder("Source")
        XCTAssertTrue(row("Payload.bin").waitForExistence(timeout: 8), "Cancel must leave the source file")
    }

    func testHungPasteCanBeCancelledFromTheKeyboard() {
        launch(["--ui-testing", "--hang-file-operations"])
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("c", modifierFlags: .command)
        button("toolbar.home").click()
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(app.buttons["fileOperation.cancel"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(button("toolbar.home").isHittable)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForAbsence(app.buttons["fileOperation.cancel"], timeout: 4))
        XCTAssertFalse(row("Notes.txt").waitForExistence(timeout: 2))
        XCTAssertTrue(row("Archive.zip").exists)
    }

    private func launch(_ arguments: [String]) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
    }

    private func openFolder(_ name: String) {
        let item = row(name)
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        item.doubleClick()
    }

    private func row(_ name: String) -> XCUIElement {
        app.tables["fileList"].staticTexts[name]
    }

    private func button(_ identifier: String) -> XCUIElement {
        app.buttons[identifier]
    }

    private func alertText(containing fragment: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", fragment, fragment)).firstMatch
    }

    private func dismissAlert() {
        let ok = app.dialogs.buttons["OK"]
        if ok.waitForExistence(timeout: 2) {
            ok.click()
            return
        }
        app.typeKey(.escape, modifierFlags: [])
    }

    private func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
