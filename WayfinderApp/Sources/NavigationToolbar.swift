import AppKit

extension NSToolbarItem.Identifier {
    static let wayfinderBack = NSToolbarItem.Identifier("wayfinder.back")
    static let wayfinderForward = NSToolbarItem.Identifier("wayfinder.forward")
    static let wayfinderUp = NSToolbarItem.Identifier("wayfinder.up")
    static let wayfinderHome = NSToolbarItem.Identifier("wayfinder.home")
    static let wayfinderHidden = NSToolbarItem.Identifier("wayfinder.hidden")
    static let wayfinderViewMode = NSToolbarItem.Identifier("wayfinder.viewMode")
}

final class NavigationToolbarController: NSObject, NSToolbarDelegate {
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onUp: (() -> Void)?
    var onHome: (() -> Void)?
    var onToggleHidden: (() -> Void)?
    var onViewMode: ((Bool) -> Void)?

    let toolbar: NSToolbar
    private var buttons: [NSToolbarItem.Identifier: NSButton] = [:]
    private var viewModeControl: NSSegmentedControl?
    private var updatingViewMode = false
    private var restoring = false
    private let required: [NSToolbarItem.Identifier] = [
        .wayfinderBack, .wayfinderForward, .wayfinderUp, .wayfinderHome, .wayfinderViewMode
    ]

    override init() {
        toolbar = NSToolbar(identifier: "wayfinder.toolbar")
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        if #available(macOS 15.0, *) {
            toolbar.allowsDisplayModeCustomization = false
        }
        toolbar.autosavesConfiguration = true
    }

    func install(on window: NSWindow) {
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        reconcileRequiredItems()
    }

    func setEnabled(back: Bool, forward: Bool, up: Bool, hiddenShown: Bool) {
        buttons[.wayfinderBack]?.isEnabled = back
        buttons[.wayfinderForward]?.isEnabled = forward
        buttons[.wayfinderUp]?.isEnabled = up
        buttons[.wayfinderHome]?.isEnabled = true
        buttons[.wayfinderHidden]?.state = hiddenShown ? .on : .off
    }

    func setDiskSpaceSelected(_ selected: Bool) {
        guard let control = viewModeControl else { return }
        let index = selected ? 1 : 0
        guard control.selectedSegment != index else { return }
        updatingViewMode = true
        control.selectedSegment = index
        updatingViewMode = false
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        required + [.space, .flexibleSpace, .wayfinderHidden]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.wayfinderBack, .wayfinderForward, .wayfinderUp, .space, .wayfinderHome, .wayfinderViewMode, .flexibleSpace, .wayfinderHidden]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .wayfinderBack:
            return item(identifier: itemIdentifier, title: "Back", symbol: "chevron.backward", tip: "Back (⌥←)", action: #selector(backPressed), accessibility: "toolbar.back")
        case .wayfinderForward:
            return item(identifier: itemIdentifier, title: "Forward", symbol: "chevron.forward", tip: "Forward (⌥→)", action: #selector(forwardPressed), accessibility: "toolbar.forward")
        case .wayfinderUp:
            return item(identifier: itemIdentifier, title: "Up", symbol: "arrow.up", tip: "Enclosing folder (⌥↑)", action: #selector(upPressed), accessibility: "toolbar.up")
        case .wayfinderHome:
            return item(identifier: itemIdentifier, title: "Home", symbol: "house.fill", tip: "Go to Home", action: #selector(homePressed), accessibility: "toolbar.home")
        case .wayfinderHidden:
            return item(identifier: itemIdentifier, title: "Hidden", symbol: "eye", tip: "Show hidden files (⌘⇧.)", action: #selector(hiddenPressed), accessibility: "toolbar.hidden", sticky: true)
        case .wayfinderViewMode:
            return viewModeItem()
        default:
            return nil
        }
    }

    func toolbarDidRemoveItem(_ notification: Notification) {
        guard !restoring, let item = notification.userInfo?["item"] as? NSToolbarItem else { return }
        guard required.contains(item.itemIdentifier) else { return }
        restoring = true
        reconcileRequiredItems()
        restoring = false
    }

    private func reconcileRequiredItems() {
        var cursor = 0
        for identifier in required {
            if let existing = toolbar.items.firstIndex(where: { $0.itemIdentifier == identifier }) {
                cursor = existing + 1
                continue
            }
            let index = min(cursor, toolbar.items.count)
            toolbar.insertItem(withItemIdentifier: identifier, at: index)
            cursor = index + 1
        }
    }

    private func item(
        identifier: NSToolbarItem.Identifier,
        title: String,
        symbol: String,
        tip: String,
        action: Selector,
        accessibility: String,
        sticky: Bool = false
    ) -> NSToolbarItem {
        let button = NSButton()
        button.title = title
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.bezelStyle = .texturedRounded
        button.font = .systemFont(ofSize: 13, weight: .semibold)
        button.toolTip = tip
        button.target = self
        button.action = action
        button.setButtonType(sticky ? .pushOnPushOff : .momentaryPushIn)
        button.setAccessibilityIdentifier(accessibility)
        button.setAccessibilityLabel(title)
        button.identifier = NSUserInterfaceItemIdentifier(accessibility)
        button.sizeToFit()
        buttons[identifier] = button

        let item = NSToolbarItem(itemIdentifier: identifier)
        item.view = button
        item.label = title
        item.paletteLabel = title
        item.toolTip = tip
        item.autovalidates = false
        item.visibilityPriority = .high
        let size = NSSize(width: button.fittingSize.width + 12, height: max(button.fittingSize.height, 28))
        item.minSize = size
        item.maxSize = size
        return item
    }

    private func viewModeItem() -> NSToolbarItem {
        let control = NSSegmentedControl()
        control.segmentStyle = .texturedRounded
        control.trackingMode = .selectOne
        control.segmentCount = 2
        control.setLabel("List", forSegment: 0)
        control.setLabel("Disk Space", forSegment: 1)
        control.setToolTip("File list", forSegment: 0)
        control.setToolTip("Disk space (⌘⇧D)", forSegment: 1)
        control.setWidth(72, forSegment: 0)
        control.setWidth(108, forSegment: 1)
        control.selectedSegment = 0
        control.font = .systemFont(ofSize: 13, weight: .medium)
        control.target = self
        control.action = #selector(viewModeChanged)
        control.identifier = NSUserInterfaceItemIdentifier("toolbar.viewMode")
        control.setAccessibilityElement(true)
        control.setAccessibilityIdentifier("toolbar.viewMode")
        control.setAccessibilityLabel("View")
        control.setAccessibilityRole(.radioGroup)
        viewModeControl = control
        let item = NSToolbarItem(itemIdentifier: .wayfinderViewMode)
        item.view = control
        item.label = "View"
        item.paletteLabel = "List or Disk Space"
        item.toolTip = "Switch between the file list and disk space"
        item.autovalidates = false
        item.visibilityPriority = .high
        let size = NSSize(width: 188, height: 28)
        item.minSize = size
        item.maxSize = size
        return item
    }

    @objc private func backPressed() { onBack?() }
    @objc private func forwardPressed() { onForward?() }
    @objc private func upPressed() { onUp?() }
    @objc private func homePressed() { onHome?() }
    @objc private func hiddenPressed() { onToggleHidden?() }

    @objc private func viewModeChanged() {
        guard !updatingViewMode, let control = viewModeControl else { return }
        onViewMode?(control.selectedSegment == 1)
    }
}
