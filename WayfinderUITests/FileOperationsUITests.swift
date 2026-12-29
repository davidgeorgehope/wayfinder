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
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), "New Folder should open inline rename. \(app.debugDescription)")
        XCTAssertEqual(rename.label, "untitled folder")
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("Inbox")
        app.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(row("Inbox").waitForExistence(timeout: 8))
        XCTAssertFalse(renameField().exists)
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
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        assertEditMenu(undoEnabled: false, redoEnabled: true, undoTitle: "Undo Move to Trash", redoTitle: "Redo Move to Trash")
    }

    func testContextMenuOnRowAndEmptyArea() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        row("Documents").rightClick()
        let rowMenu = contextMenu()
        XCTAssertTrue(rowMenu.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(rowMenu.menuItems["Open"].exists)
        XCTAssertTrue(rowMenu.menuItems["Open With"].exists)
        XCTAssertTrue(rowMenu.menuItems["Quick Look"].exists)
        XCTAssertTrue(rowMenu.menuItems["Cut"].exists)
        XCTAssertTrue(rowMenu.menuItems["Copy"].exists)
        XCTAssertTrue(rowMenu.menuItems["Paste"].exists)
        XCTAssertTrue(rowMenu.menuItems["Rename"].exists)
        XCTAssertTrue(rowMenu.menuItems["Duplicate"].exists)
        XCTAssertTrue(rowMenu.menuItems["Move to Trash"].exists)
        XCTAssertTrue(rowMenu.menuItems["New Folder"].exists)
        XCTAssertTrue(rowMenu.menuItems["Copy Path"].exists)
        XCTAssertTrue(rowMenu.menuItems["Reveal in Finder"].exists)
        XCTAssertFalse(rowMenu.menuItems["Open in Terminal"].exists)
        app.typeKey(.escape, modifierFlags: [])

        rightClickEmptyListArea()
        let emptyMenu = contextMenu()
        XCTAssertTrue(emptyMenu.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(emptyMenu.menuItems["Paste"].exists)
        XCTAssertTrue(emptyMenu.menuItems["New Folder"].exists)
        XCTAssertFalse(emptyMenu.menuItems["Open in Terminal"].exists)
        XCTAssertFalse(emptyMenu.menuItems["Rename"].exists)
        XCTAssertFalse(emptyMenu.menuItems["Cut"].exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    func testCutDimsSelectionAndEscapeRestoresAppearance() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("x", modifierFlags: .command)
        XCTAssertTrue(waitForCutState("Notes.txt", timeout: 4), cutState())

        button("toolbar.home").click()
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        XCTAssertEqual(cutState(), "", "Home should not list Documents/Notes.txt, but the cut stays pending")

        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForCutState("Notes.txt", timeout: 4), cutState())

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForCutState("", timeout: 4), cutState())
        XCTAssertTrue(row("Notes.txt").exists)
    }

    func testEscapeCancelsCutSoPasteDoesNotCopyTheFiles() {
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        row("Archive.zip").click()
        app.typeKey("x", modifierFlags: .command)
        XCTAssertTrue(waitForCutState("Archive.zip", timeout: 4), cutState())
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForCutState("", timeout: 4), cutState())

        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 4))
        XCTAssertFalse(row("Archive copy.zip").waitForExistence(timeout: 2))
        XCTAssertTrue(row("Archive.zip").exists)
    }

    func testEscapeAfterCutRestoresTheEarlierCopy() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("c", modifierFlags: .command)

        button("toolbar.home").click()
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        row("Archive.zip").click()
        app.typeKey("x", modifierFlags: .command)
        XCTAssertTrue(waitForCutState("Archive.zip", timeout: 4), cutState())
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForCutState("", timeout: 4), cutState())

        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertFalse(row("Archive copy.zip").exists)
        XCTAssertTrue(row("Archive.zip").exists)
    }

    func testCutThenPasteMovesTheFile() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("x", modifierFlags: .command)
        XCTAssertTrue(waitForCutState("Notes.txt", timeout: 4), cutState())

        button("toolbar.home").click()
        XCTAssertTrue(row("Downloads").waitForExistence(timeout: 8))
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForCutState("", timeout: 4), cutState())

        button("toolbar.home").click()
        openFolder("Documents")
        XCTAssertTrue(row("Projects").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))
    }

    func testCopyThenPasteLeavesTheOriginal() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("c", modifierFlags: .command)
        XCTAssertEqual(cutState(), "")

        button("toolbar.home").click()
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))

        button("toolbar.home").click()
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
    }

    func testInlineRenameKeepsTextCutAndPaste() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        app.typeKey("n", modifierFlags: [.command, .shift])
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), app.debugDescription)
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeKey("x", modifierFlags: .command)
        XCTAssertEqual(cutState(), "", "Cutting text in the rename field must not cut files")
        rename.typeText("Inbox")
        app.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(row("Inbox").waitForExistence(timeout: 8))
    }

    func testRenameUndoThenRedo() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey(.F2, modifierFlags: [])
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), app.debugDescription)
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("V3Renamed.txt")
        app.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(row("V3Renamed.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForAbsence(row("V3Renamed.txt"), timeout: 8))

        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(row("V3Renamed.txt").waitForExistence(timeout: 8), "Redo should restore the renamed file. \(app.debugDescription)")
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))
    }

    func testCopyPasteUndoThenRedo() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("c", modifierFlags: .command)
        button("toolbar.home").click()
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))
        XCTAssertTrue(row("Archive.zip").exists)

        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8), "Redo should paste the copy again. \(app.debugDescription)")
    }

    func testCutPasteUndoThenRedo() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("x", modifierFlags: .command)
        button("toolbar.home").click()
        openFolder("Downloads")
        XCTAssertTrue(row("Archive.zip").waitForExistence(timeout: 8))
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(row("Notes.txt"), timeout: 8))
        button("toolbar.home").click()
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8), "Undo should put the cut file back")

        button("toolbar.home").click()
        openFolder("Downloads")
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8), "Redo should move the file again. \(app.debugDescription)")
    }

    func testDuplicateUndoRedoKeepsTheCopySelected() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(row("Notes copy.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForSelection("Notes copy.txt", timeout: 4), selection())
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(row("Notes copy.txt"), timeout: 8))
        XCTAssertTrue(waitForSelection("Notes.txt", timeout: 4), selection())
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertTrue(row("Notes copy.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(waitForSelection("Notes copy.txt", timeout: 4), selection())
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForAbsence(row("Notes copy.txt"), timeout: 8))
        assertEditMenu(undoEnabled: false, redoEnabled: true, undoTitle: "Undo Duplicate", redoTitle: "Redo Duplicate")
    }

    func testRenameCollisionShowsTheExistingName() {
        openFolder("Documents")
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        row("Notes.txt").click()
        app.typeKey(.F2, modifierFlags: [])
        let rename = renameField()
        XCTAssertTrue(rename.waitForExistence(timeout: 8), app.debugDescription)
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("Projects")
        app.typeKey(.enter, modifierFlags: [])
        XCTAssertTrue(alertText(containing: "already taken").waitForExistence(timeout: 8), app.debugDescription)
        dismissAlert()
        XCTAssertTrue(row("Notes.txt").waitForExistence(timeout: 8))
        XCTAssertTrue(row("Projects").exists)
    }

    func testPathFieldKeepsTextCopyAndPaste() {
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))
        row("Documents").click()
        app.typeKey("x", modifierFlags: .command)
        XCTAssertTrue(waitForCutState("Documents", timeout: 4), cutState())

        app.typeKey("l", modifierFlags: .command)
        let field = app.textFields["path.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeKey("a", modifierFlags: .command)
        field.typeKey("c", modifierFlags: .command)
        field.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(waitForCutState("Documents", timeout: 4), "Pasting in the path field must not paste files")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertFalse(app.textFields["path.field"].exists)
        XCTAssertTrue(waitForCutState("Documents", timeout: 4), cutState())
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

    private func cutState() -> String {
        let probe = app.descendants(matching: .any)["fileList.cut"]
        return (probe.value as? String) ?? ""
    }

    private func waitForCutState(_ expected: String, timeout: TimeInterval) -> Bool {
        let probe = app.descendants(matching: .any)["fileList.cut"]
        guard probe.waitForExistence(timeout: timeout) else { return false }
        let matched = NSPredicate { evaluated, _ in
            guard let element = evaluated as? XCUIElement else { return false }
            return ((element.value as? String) ?? "") == expected
        }
        let expectation = XCTNSPredicateExpectation(predicate: matched, object: probe)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func renameField() -> XCUIElement {
        let field = app.textFields["fileList.rename"]
        if field.exists { return field }
        return app.descendants(matching: .any)["fileList.rename"]
    }

    /// The open contextual menu is attached to the window. Menu-bar menus live
    /// under the menu bar, so this query does not see Edit ▸ Rename.
    private func contextMenu() -> XCUIElement {
        app.windows.firstMatch.menus.firstMatch
    }

    private func rightClickEmptyListArea() {
        let table = app.tables["fileList"]
        table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).rightClick()
    }

    private func waitForAbsence(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: gone, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func selection() -> String {
        let probe = app.descendants(matching: .any)["fileList.selection"]
        return (probe.value as? String) ?? ""
    }

    private func waitForSelection(_ expected: String, timeout: TimeInterval) -> Bool {
        let probe = app.descendants(matching: .any)["fileList.selection"]
        guard probe.waitForExistence(timeout: timeout) else { return false }
        let matched = NSPredicate { evaluated, _ in
            guard let element = evaluated as? XCUIElement else { return false }
            return ((element.value as? String) ?? "") == expected
        }
        let expectation = XCTNSPredicateExpectation(predicate: matched, object: probe)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func alertText(containing fragment: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "value CONTAINS[c] %@ OR label CONTAINS[c] %@", fragment, fragment)).firstMatch
    }

    private func assertEditMenu(undoEnabled: Bool, redoEnabled: Bool, undoTitle: String, redoTitle: String) {
        let edit = app.menuBars.menuBarItems["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        edit.click()
        // A disabled Undo item is titled "Undo", not "Undo Duplicate". Match the
        // stable undo:/redo: identifiers and wait for the enabled state.
        let undo = app.menuItems.matching(NSPredicate(format: "identifier == %@", "undo:")).firstMatch
        let redo = app.menuItems.matching(NSPredicate(format: "identifier == %@", "redo:")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(redo.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(waitForEnabled(undo, undoEnabled), "\(undoTitle) enabled=\(undo.isEnabled). \(app.debugDescription)")
        XCTAssertTrue(waitForEnabled(redo, redoEnabled), "\(redoTitle) enabled=\(redo.isEnabled). \(app.debugDescription)")
        if redoEnabled {
            XCTAssertEqual(redo.title, redoTitle)
        }
        app.typeKey(.escape, modifierFlags: [])
    }

    private func waitForEnabled(_ element: XCUIElement, _ enabled: Bool) -> Bool {
        let matched = NSPredicate(format: "enabled == %@", NSNumber(value: enabled))
        let expectation = XCTNSPredicateExpectation(predicate: matched, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 4) == .completed
    }

    private func dismissAlert() {
        let ok = app.dialogs.buttons["OK"]
        if ok.waitForExistence(timeout: 2) {
            ok.click()
            return
        }
        app.typeKey(.escape, modifierFlags: [])
    }
}
