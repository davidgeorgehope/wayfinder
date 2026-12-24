import AppKit
import Quartz
import WayfinderCore

final class FileListTableView: NSTableView, NSSpringLoadingDestination {
    var onOpenSelection: (() -> Void)?
    var onRenameSelection: (() -> Void)?
    var returnKeyBehavior: ReturnKeyBehavior = .open
    var isRenaming: () -> Bool = { false }
    var onQuickLook: (() -> Void)?
    var onTrashSelection: (() -> Void)?
    var onContextMenu: ((Int) -> NSMenu?)?
    var onSpringOpen: ((Int) -> Void)?
    var quickLook: QuickLookController?

    private var springRow = -1
    private var presentingMenu = false

    override func keyDown(with event: NSEvent) {
        if event.specialKey == .carriageReturn || event.specialKey == .enter {
            switch FileListKeyboard.actionForReturn(
                behavior: returnKeyBehavior,
                hasSelection: selectedRow >= 0,
                isRenaming: isRenaming()
            ) {
            case .openSelection:
                onOpenSelection?()
            case .renameSelection:
                onRenameSelection?()
            case .none:
                break
            }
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

    override func rightMouseDown(with event: NSEvent) {
        presentContextMenu(with: event)
    }

    /// Control-click and the contextual-menu gesture both arrive here.
    /// The menu is popped below the clicked row so the file name stays readable.
    override func menu(for event: NSEvent) -> NSMenu? {
        presentContextMenu(with: event)
        return nil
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

    private func presentContextMenu(with event: NSEvent) {
        guard !presentingMenu else { return }
        let point = convert(event.locationInWindow, from: nil)
        let clickedRow = row(at: point)
        if clickedRow >= 0 {
            if !selectedRowIndexes.contains(clickedRow) {
                selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
            }
        } else {
            deselectAll(nil)
        }
        guard let menu = onContextMenu?(clickedRow) else { return }
        presentingMenu = true
        menu.popUp(positioning: nil, at: menuOrigin(for: point, row: clickedRow), in: self)
        presentingMenu = false
    }

    /// Place the menu just below the clicked row, beside the pointer, so the
    /// name in that row stays visible.
    private func menuOrigin(for point: NSPoint, row: Int) -> NSPoint {
        var origin = point
        origin.x += 12
        if row >= 0 {
            origin.y = rect(ofRow: row).maxY + 2
        } else {
            origin.y += 4
        }
        return origin
    }
}
