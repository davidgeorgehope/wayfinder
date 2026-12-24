import XCTest
import WayfinderCore

final class FileListKeyboardTests: XCTestCase {
    func testDefaultReturnOpensTheSelection() {
        XCTAssertEqual(
            FileListKeyboard.actionForReturn(behavior: .open, hasSelection: true, isRenaming: false),
            .openSelection
        )
    }

    func testRenameSettingMakesReturnStartRename() {
        XCTAssertEqual(
            FileListKeyboard.actionForReturn(behavior: .rename, hasSelection: true, isRenaming: false),
            .renameSelection
        )
    }

    func testReturnDoesNothingWithoutASelection() {
        XCTAssertEqual(
            FileListKeyboard.actionForReturn(behavior: .open, hasSelection: false, isRenaming: false),
            .none
        )
        XCTAssertEqual(
            FileListKeyboard.actionForReturn(behavior: .rename, hasSelection: false, isRenaming: false),
            .none
        )
    }

    func testReturnDuringInlineRenameIsLeftToTheNameField() {
        XCTAssertEqual(
            FileListKeyboard.actionForReturn(behavior: .open, hasSelection: true, isRenaming: true),
            .none
        )
        XCTAssertEqual(
            FileListKeyboard.actionForReturn(behavior: .rename, hasSelection: true, isRenaming: true),
            .none
        )
    }
}
