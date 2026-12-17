import AppKit

final class FileListTableView: NSTableView {
    var onOpenSelection: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.specialKey == .carriageReturn || event.specialKey == .enter {
            onOpenSelection?()
            return
        }
        super.keyDown(with: event)
    }
}
