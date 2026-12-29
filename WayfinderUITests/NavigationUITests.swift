import CoreGraphics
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
        XCTAssertTrue(row("Desktop").isHittable, "The first row should sit below the column header")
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

    func testDefaultWindowFitsEveryColumn() {
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        XCTAssertTrue(row("Documents").waitForExistence(timeout: 8))

        let screenWidth = CGDisplayBounds(CGMainDisplayID()).width
        // 1040 is the designed frame width. A narrower runner display clamps it.
        let minimumWidth: CGFloat = screenWidth >= 1280 ? 1040 : max(780, screenWidth - 80)
        let wideEnough = NSPredicate { evaluated, _ in
            guard let element = evaluated as? XCUIElement else { return false }
            return element.frame.width + 0.5 >= minimumWidth
        }
        expectation(for: wideEnough, evaluatedWith: window)
        waitForExpectations(timeout: 4)
        XCTAssertGreaterThanOrEqual(
            window.frame.width,
            minimumWidth,
            "screen \(screenWidth) window \(window.frame)"
        )

        let columns: [(title: String, id: String, minimum: Int)] = [
            ("Name", "name", 100),
            ("Date Modified", "date", 150),
            ("Size", "size", 90),
            ("Kind", "kind", 100)
        ]
        let probe = app.descendants(matching: .any)["fileList.layout"]
        XCTAssertTrue(probe.waitForExistence(timeout: 4), app.debugDescription)
        let published = NSPredicate { evaluated, _ in
            guard let element = evaluated as? XCUIElement else { return false }
            return (element.value as? String)?.contains("fits=") == true
        }
        expectation(for: published, evaluatedWith: probe)
        waitForExpectations(timeout: 4)
        let summary = probe.value as? String ?? ""
        XCTAssertEqual(layoutValue(summary, "fits") ?? -1, 1, summary)
        let edge = layoutValue(summary, "edge") ?? 0
        let visible = layoutValue(summary, "visible") ?? 0
        XCTAssertGreaterThan(visible, 0, summary)
        XCTAssertLessThanOrEqual(edge, visible + 1, summary)
        for column in columns {
            XCTAssertGreaterThanOrEqual(layoutValue(summary, column.id) ?? 0, column.minimum, summary)
        }

        let scroll = app.scrollViews["fileList.scroll"]
        if scroll.exists {
            let table = app.tables["fileList"]
            for column in columns {
                let element = columnElement(title: column.title, id: column.id, table: table)
                guard element.exists, element.frame.width >= CGFloat(column.minimum) else { continue }
                XCTAssertLessThanOrEqual(
                    element.frame.maxX,
                    scroll.frame.maxX + 2,
                    "\(column.title) \(element.frame) scroll \(scroll.frame) \(summary)"
                )
            }
        }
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

    private func layoutValue(_ summary: String, _ key: String) -> Int? {
        for part in summary.split(separator: ";") {
            let bits = part.split(separator: "=", maxSplits: 1)
            if bits.count == 2, bits[0] == Substring(key), let value = Int(bits[1]) {
                return value
            }
        }
        return nil
    }

    private func columnElement(title: String, id: String, table: XCUIElement) -> XCUIElement {
        let byTitle = table.tableColumns[title]
        if byTitle.exists { return byTitle }
        let byIdentifier = table.tableColumns[id]
        if byIdentifier.exists { return byIdentifier }
        let header = table.descendants(matching: .any)["column.\(id)"]
        if header.exists { return header }
        let any = app.descendants(matching: .any)["column.\(id)"]
        if any.exists { return any }
        return table.buttons[title]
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
        let modes = viewModeControl()
        clickViewMode("Disk Space", index: 1, in: modes)

        let sunburst = app.groups["sunburst.view"]
        XCTAssertTrue(sunburst.waitForExistence(timeout: 8))
        XCTAssertFalse(app.tables["fileList"].isHittable)
        let center = app.staticTexts["sunburst.center"]
        XCTAssertTrue(center.waitForExistence(timeout: 8))
        let centerText = (center.value as? String) ?? center.label
        XCTAssertTrue(centerText.contains("Home"), centerText)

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

        clickViewMode("List", index: 0, in: modes)
        let listTable = app.tables["fileList"]
        XCTAssertTrue(listTable.waitForExistence(timeout: 8))
        XCTAssertTrue(listTable.isHittable)
        XCTAssertTrue(listTable.staticTexts["Documents"].waitForExistence(timeout: 8))
        XCTAssertTrue(listTable.staticTexts["Desktop"].isHittable)
    }

    private func viewModeControl() -> XCUIElement {
        let control = app.descendants(matching: .any)["toolbar.viewMode"]
        XCTAssertTrue(control.waitForExistence(timeout: 8), app.debugDescription)
        return control
    }

    private func clickViewMode(_ title: String, index: Int, in control: XCUIElement) {
        let candidates = [
            control.buttons[title],
            control.radioButtons[title],
            app.radioButtons[title],
            app.buttons[title]
        ]
        for candidate in candidates where candidate.exists {
            candidate.click()
            return
        }
        let segment = control.descendants(matching: .any).element(boundBy: index)
        if segment.exists {
            segment.click()
            return
        }
        control.coordinate(withNormalizedOffset: CGVector(dx: index == 0 ? 0.28 : 0.72, dy: 0.5)).click()
    }
}

final class GrantAccessUITests: XCTestCase {
    func testFreshLaunchAsksForFolderAccess() {
        let app = XCUIApplication()
        app.launchArguments = ["--fresh-access"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["grant.access"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["grant.access"].label, "Grant access to your Home folder")
        XCTAssertTrue(app.buttons["toolbar.home"].exists)
        app.terminate()
    }
}
