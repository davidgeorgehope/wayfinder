import XCTest
import WayfinderCore

final class FileNameRulesTests: XCTestCase {
    func testRejectsEmptyReservedAndIllegalNames() {
        XCTAssertEqual(FileNameRules.validate(""), .empty)
        XCTAssertEqual(FileNameRules.validate("   "), .empty)
        XCTAssertEqual(FileNameRules.validate("."), .reserved)
        XCTAssertEqual(FileNameRules.validate(".."), .reserved)
        XCTAssertEqual(FileNameRules.validate("a/b"), .invalidCharacters)
        XCTAssertEqual(FileNameRules.validate("a:b"), .invalidCharacters)
        XCTAssertEqual(FileNameRules.validate(String(repeating: "a", count: 256)), .tooLong)
        XCTAssertNil(FileNameRules.validate("Notes.txt"))
        XCTAssertNil(FileNameRules.validate("untitled folder"))
        XCTAssertEqual(FileNameError.duplicate("Notes.txt").errorDescription, "The name “Notes.txt” is already taken.")
        XCTAssertEqual(FileNameError.empty.errorDescription, "The name can’t be empty.")
    }

    func testRenameSelectionKeepsTheExtension() {
        XCTAssertEqual(FileNameRules.renameSelection(for: "Notes.txt", isDirectory: false), NSRange(location: 0, length: 5))
        XCTAssertEqual(FileNameRules.renameSelection(for: "Archive.tar.gz", isDirectory: false), NSRange(location: 0, length: 11))
        XCTAssertEqual(FileNameRules.renameSelection(for: "Documents", isDirectory: true), NSRange(location: 0, length: 9))
        XCTAssertEqual(FileNameRules.renameSelection(for: "README", isDirectory: false), NSRange(location: 0, length: 6))
        XCTAssertEqual(FileNameRules.renameSelection(for: ".gitignore", isDirectory: false), NSRange(location: 0, length: 10))
    }

    func testUntitledFolderUsesFinderNumbers() {
        XCTAssertEqual(FileNameRules.untitledFolderName(existing: []), "untitled folder")
        XCTAssertEqual(FileNameRules.untitledFolderName(existing: ["untitled folder"]), "untitled folder 2")
        XCTAssertEqual(
            FileNameRules.untitledFolderName(existing: ["untitled folder", "untitled folder 2"]),
            "untitled folder 3"
        )
        XCTAssertEqual(FileNameRules.untitledFolderName(existing: ["Untitled Folder"]), "untitled folder 2")
    }

    func testDuplicateUsesCopyThenCopyN() {
        XCTAssertEqual(
            FileNameRules.duplicateName(for: "Notes.txt", isDirectory: false, existing: ["Notes.txt"]),
            "Notes copy.txt"
        )
        XCTAssertEqual(
            FileNameRules.duplicateName(for: "Notes.txt", isDirectory: false, existing: ["Notes.txt", "Notes copy.txt"]),
            "Notes copy 2.txt"
        )
        XCTAssertEqual(
            FileNameRules.duplicateName(for: "Notes copy.txt", isDirectory: false, existing: ["Notes copy.txt", "Notes copy 2.txt"]),
            "Notes copy 3.txt"
        )
        XCTAssertEqual(
            FileNameRules.duplicateName(for: "untitled folder", isDirectory: true, existing: ["untitled folder"]),
            "untitled folder copy"
        )
        XCTAssertEqual(
            FileNameRules.duplicateName(for: "README", isDirectory: false, existing: ["README"]),
            "README copy"
        )
    }

    func testKeepBothUsesATrailingNumber() {
        XCTAssertEqual(
            FileNameRules.keepBothName(for: "Notes.txt", isDirectory: false, existing: ["Notes.txt"]),
            "Notes 2.txt"
        )
        XCTAssertEqual(
            FileNameRules.keepBothName(for: "Notes.txt", isDirectory: false, existing: ["Notes.txt", "Notes 2.txt"]),
            "Notes 3.txt"
        )
        XCTAssertEqual(
            FileNameRules.keepBothName(for: "Projects", isDirectory: true, existing: ["Projects"]),
            "Projects 2"
        )
        XCTAssertEqual(
            FileNameRules.keepBothName(for: "Notes.txt", isDirectory: false, existing: []),
            "Notes.txt"
        )
    }
}
