import AppKit
import Quartz

final class FileListTableView: NSTableView, NSSpringLoadingDestination {
    var onOpenSelection: (() -> Void)?
    var onRenameSelection: (() -> Void)?
    var onQuickLook: (() -> Void)?
    var onTrashSelection: (() -> Void)?
    var onContextMenu: ((Int) -> NSMenu?)?
    var onSpringOpen: ((Int) -> Void)?
    var quickLook: QuickLookController?

    private var springRow = -1

    override func keyDown(with event: NSEvent) {
        if event.specialKey == .carriageReturn || event.specialKey == .enter {
            onOpenSelection?()
            return
        }
        if event.keyCode == 120 { // F2
            onRenameSelection?()
            return
        }
        if event.charactersIgnoringModifiers == " ", event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty {
            onQuickLook?()
            return
        }
        if event.specialKey == .delete, event.modifierFlags.contains(.command) {
            onTrashSelection?()
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        if row >= 0, !selectedRowIndexes.contains(row) {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        return onContextMenu?(row)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        quickLook != nil
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = quickLook
        panel.delegate = quickLook
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func springLoadingEntered(_ draggingInfo: NSDraggingInfo) -> NSSpringLoadingOptions {
        let point = convert(draggingInfo.draggingLocation, from: nil)
        springRow = row(at: point)
        return springRow >= 0 ? .enabled : .disabled
    }

    func springLoadingActivated(_ activated: Bool, draggingInfo: NSDraggingInfo) {
        if activated, springRow >= 0 {
            onSpringOpen?(springRow)
        }
    }

    func springLoadingHighlightChanged(_ draggingInfo: NSDraggingInfo) {
        let point = convert(draggingInfo.draggingLocation, from: nil)
        springRow = row(at: point)
    }

    func springLoadingUpdated(_ draggingInfo: NSDraggingInfo) {
        springLoadingHighlightChanged(draggingInfo)
    }
}
