import AppKit
import WayfinderCore

enum WayfinderMenuTag {
    static let sortName = 1
    static let sortDate = 2
    static let sortSize = 3
    static let sortKind = 4
    static let openWith = 10

    static func sortKey(for tag: Int) -> SortKey? {
        switch tag {
        case sortName: return .name
        case sortDate: return .dateModified
        case sortSize: return .size
        case sortKind: return .kind
        default: return nil
        }
    }
}

enum MainMenu {
    static func install() {
        let main = NSMenu()
        main.addItem(topItem(submenu: appMenu(), title: "Wayfinder"))
        main.addItem(topItem(submenu: fileMenu(), title: "File"))
        main.addItem(topItem(submenu: editMenu(), title: "Edit"))
        main.addItem(topItem(submenu: viewMenu(), title: "View"))
        main.addItem(topItem(submenu: goMenu(), title: "Go"))
        main.addItem(topItem(submenu: windowMenu(), title: "Window"))
        main.addItem(topItem(submenu: helpMenu(), title: "Help"))
        NSApp.mainMenu = main
    }

    static func apply(_ shortcuts: NavigationShortcutStore) {
        guard let go = NSApp.mainMenu?.item(withTitle: "Go")?.submenu else { return }
        apply(shortcuts.chords(for: .back).first, to: go.item(withTitle: "Back"))
        apply(shortcuts.chords(for: .forward).first, to: go.item(withTitle: "Forward"))
        apply(shortcuts.chords(for: .up).first, to: go.item(withTitle: "Enclosing Folder"))
        apply(shortcuts.chords(for: .openSelection).first, to: go.items.first(where: { $0.title == "Open" && $0.action == #selector(MainWindowController.openSelected(_:)) }))
        apply(shortcuts.chords(for: .home).first, to: go.item(withTitle: "Home"))
        apply(shortcuts.chords(for: .editPath).first, to: go.item(withTitle: "Go to Folder…"))
        if let edit = NSApp.mainMenu?.item(withTitle: "Edit")?.submenu {
            apply(shortcuts.chords(for: .rename).first, to: edit.item(withTitle: "Rename"))
        }
    }

    private static func apply(_ chord: KeyChord?, to item: NSMenuItem?) {
        guard let item else { return }
        guard let chord else {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
            return
        }
        switch chord.key {
        case .character(let value):
            item.keyEquivalent = value
        case .leftArrow:
            item.keyEquivalent = functionKey(NSLeftArrowFunctionKey)
        case .rightArrow:
            item.keyEquivalent = functionKey(NSRightArrowFunctionKey)
        case .upArrow:
            item.keyEquivalent = functionKey(NSUpArrowFunctionKey)
        case .downArrow:
            item.keyEquivalent = functionKey(NSDownArrowFunctionKey)
        case .function(let number):
            item.keyEquivalent = functionKey(NSF1FunctionKey + (number - 1))
        }
        var mask: NSEvent.ModifierFlags = []
        if chord.command { mask.insert(.command) }
        if chord.option { mask.insert(.option) }
        if chord.control { mask.insert(.control) }
        if chord.shift { mask.insert(.shift) }
        item.keyEquivalentModifierMask = mask
    }

    private static func topItem(submenu: NSMenu, title: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.title = title
        item.submenu = submenu
        submenu.title = title
        return item
    }

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Wayfinder")
        menu.addItem(withTitle: "About Wayfinder", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        menu.addItem(.separator())
        let services = NSMenu()
        NSApp.servicesMenu = services
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        menu.addItem(servicesItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Hide Wayfinder", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = menu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Wayfinder", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(withTitle: "New Window", action: #selector(AppDelegate.newWindow(_:)), keyEquivalent: "n")
        let folder = menu.addItem(withTitle: "New Folder", action: #selector(MainWindowController.newFolder(_:)), keyEquivalent: "n")
        folder.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open", action: #selector(MainWindowController.openSelected(_:)), keyEquivalent: "o")
        let openWith = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
        openWith.submenu = NSMenu(title: "Open With")
        openWith.tag = WayfinderMenuTag.openWith
        menu.addItem(openWith)
        menu.addItem(withTitle: "Quick Look", action: #selector(MainWindowController.quickLookSelection(_:)), keyEquivalent: "y")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Move to Trash", action: #selector(MainWindowController.trashSelection(_:)), keyEquivalent: "\u{8}")
        menu.addItem(.separator())
        let copyPath = menu.addItem(withTitle: "Copy Path", action: #selector(MainWindowController.copyPath(_:)), keyEquivalent: "c")
        copyPath.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(withTitle: "Reveal in Finder", action: #selector(MainWindowController.revealInFinder(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(withTitle: "Undo", action: #selector(StandardEditActions.undo(_:)), keyEquivalent: "z")
        let redo = menu.addItem(withTitle: "Redo", action: #selector(StandardEditActions.redo(_:)), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        menu.addItem(withTitle: "Cut", action: #selector(StandardEditActions.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(StandardEditActions.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(StandardEditActions.paste(_:)), keyEquivalent: "v")
        let pasteMove = menu.addItem(withTitle: "Paste and Move", action: #selector(MainWindowController.pasteAndMove(_:)), keyEquivalent: "v")
        pasteMove.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(withTitle: "Select All", action: #selector(StandardEditActions.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Duplicate", action: #selector(MainWindowController.duplicateSelection(_:)), keyEquivalent: "d")
        menu.addItem(withTitle: "Rename", action: #selector(MainWindowController.renameSelection(_:)), keyEquivalent: functionKey(NSF2FunctionKey))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Filter This Folder", action: #selector(MainWindowController.beginFilter(_:)), keyEquivalent: "f")
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "View")
        menu.addItem(withTitle: "as List", action: #selector(MainWindowController.showAsList(_:)), keyEquivalent: "")
        let disk = menu.addItem(withTitle: "Disk Space", action: #selector(MainWindowController.toggleDiskSpace(_:)), keyEquivalent: "d")
        disk.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        let hidden = menu.addItem(withTitle: "Show Hidden Files", action: #selector(MainWindowController.toggleHiddenFiles(_:)), keyEquivalent: ".")
        hidden.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(withTitle: "Folders on Top", action: #selector(MainWindowController.toggleFoldersOnTop(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(sortItem("Sort by Name", tag: WayfinderMenuTag.sortName))
        menu.addItem(sortItem("Sort by Date Modified", tag: WayfinderMenuTag.sortDate))
        menu.addItem(sortItem("Sort by Size", tag: WayfinderMenuTag.sortSize))
        menu.addItem(sortItem("Sort by Kind", tag: WayfinderMenuTag.sortKind))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Remember This Folder's View", action: #selector(MainWindowController.rememberFolderView(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Use Default View for This Folder", action: #selector(MainWindowController.useDefaultFolderView(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Reload", action: #selector(MainWindowController.reload(_:)), keyEquivalent: "r")
        return menu
    }

    private static func goMenu() -> NSMenu {
        let menu = NSMenu(title: "Go")
        menu.addItem(withTitle: "Back", action: #selector(MainWindowController.goBack(_:)), keyEquivalent: "[")
        menu.addItem(withTitle: "Forward", action: #selector(MainWindowController.goForward(_:)), keyEquivalent: "]")
        let up = menu.addItem(withTitle: "Enclosing Folder", action: #selector(MainWindowController.goUp(_:)), keyEquivalent: functionKey(NSUpArrowFunctionKey))
        up.keyEquivalentModifierMask = .command
        let open = menu.addItem(withTitle: "Open", action: #selector(MainWindowController.openSelected(_:)), keyEquivalent: functionKey(NSDownArrowFunctionKey))
        open.keyEquivalentModifierMask = .option
        menu.addItem(.separator())
        let home = menu.addItem(withTitle: "Home", action: #selector(MainWindowController.goHome(_:)), keyEquivalent: "h")
        home.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(withTitle: "Go to Folder…", action: #selector(MainWindowController.beginPathEditing(_:)), keyEquivalent: "l")
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        NSApp.windowsMenu = menu
        return menu
    }

    private static func helpMenu() -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.addItem(withTitle: "Navigation Shortcuts", action: #selector(AppDelegate.showNavigationHelp(_:)), keyEquivalent: "")
        NSApp.helpMenu = menu
        return menu
    }

    private static func sortItem(_ title: String, tag: Int) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(MainWindowController.sortByMenu(_:)), keyEquivalent: "")
        item.tag = tag
        return item
    }

    private static func functionKey(_ key: Int) -> String {
        guard let scalar = UnicodeScalar(key) else { return "" }
        return String(scalar)
    }
}

@objc protocol StandardEditActions {
    func undo(_ sender: Any?)
    func redo(_ sender: Any?)
    func cut(_ sender: Any?)
    func copy(_ sender: Any?)
    func paste(_ sender: Any?)
    func selectAll(_ sender: Any?)
}
