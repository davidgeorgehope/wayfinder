import AppKit
import Quartz
import WayfinderCore

enum MainWindowMetrics {
    static let defaultWidth: CGFloat = 1040
    static let defaultHeight: CGFloat = 660
    static let minimumWidth: CGFloat = 780
    static let minimumHeight: CGFloat = 480
    static let sidebarWidth: CGFloat = 188
    static let sidebarMinimum: CGFloat = 168
    static let sidebarMaximum: CGFloat = 220
    static let contentMinimum: CGFloat = 520
}

final class MainWindowController: NSWindowController, NSWindowDelegate, NSMenuDelegate {
    var onClose: (() -> Void)?

    private let fileAccess: FileAccess
    private let homeURL: URL
    private let settings: ViewSettingsStore
    private let shortcuts: NavigationShortcutStore
    private let history: NavigationHistory
    private let pathResolver: PathResolver
    private let toolbarController = NavigationToolbarController()
    private let sidebar = SidebarViewController()
    private let fileList = FileListViewController()
    private let sunburst = SunburstViewController()
    private lazy var browser = BrowserContainerViewController(fileList: fileList, sunburst: sunburst)
    private let diskScanner: DiskUsageScanner
    private let fileOperations: ResponsiveFileOperations
    private let clipboard: FileClipboard
    private var fileOperationCancellation = IOCancellation()
    private var fileOperationInFlight = false
    private var fileOperationProgressWork: DispatchWorkItem?
    private var scopedAccessURLs: [URL] = []
    private let quickLook = QuickLookController()
    private var pendingReload = false
    private var pendingRenameURL: URL?
    private var viewMode: BrowserViewMode = .list
    private var diskTransition: SunburstTransition = .instant
    private var forceDiskScan = false
    private var diskScanTask: Task<Void, Never>?
    private var diskScanToken = 0
    private var activeDiskURL: URL?
    private let breadcrumb = BreadcrumbBar()
    private let watcher = DirectoryWatcher()
    private var allItems: [DirectoryItem] = []
    private var loadToken = 0
    private var loadCancellation = IOCancellation()
    private var disconnectedLocation: RememberedVolumeLocation?
    private var sidebarVolumeToken = 0
    private var monitors: [Any] = []
    private var scheduledFrameLock = false
    private var didInstallAutosave = false
    /// Captured before autosave is installed, so a collapse during setup cannot
    /// be written out and then read back as the user's frame.
    private let frameToRestore: NSRect?
    private let shouldPinSidebar: Bool

    private static let frameAutosaveName = "wayfinder.main.v2"
    private static let splitAutosaveName = "wayfinder.split.v2"

    init(
        fileAccess: FileAccess,
        homeURL: URL,
        settings: ViewSettingsStore,
        shortcuts: NavigationShortcutStore = NavigationShortcutStore(store: InMemoryKeyValueStore()),
        clipboard: FileClipboard = FileClipboard(),
        fileOperations: FileOperating = FileOperations()
    ) {
        let canonicalHome = homeURL.canonicalForNavigation
        self.fileAccess = fileAccess
        self.homeURL = canonicalHome
        self.settings = settings
        self.shortcuts = shortcuts
        self.clipboard = clipboard
        self.fileOperations = ResponsiveFileOperations(backend: fileOperations)
        #if DEBUG
        if ScreenshotLaunch.isActive {
            diskScanner = DiskUsageScanner(options: DiskUsageScanOptions(useLogicalSize: true))
        } else {
            diskScanner = DiskUsageScanner()
        }
        #else
        diskScanner = DiskUsageScanner()
        #endif
        history = NavigationHistory(current: NavigationSnapshot(url: canonicalHome))
        pathResolver = PathResolver(homeDirectory: canonicalHome)
        frameToRestore = Self.skipsAutosave ? nil : Self.savedFrame()
        shouldPinSidebar = Self.skipsAutosave || !Self.hasSavedSplit
        let window = WayfinderWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: MainWindowMetrics.defaultWidth,
                height: MainWindowMetrics.defaultHeight
            ),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.title = "Wayfinder"
        window.minSize = NSSize(width: MainWindowMetrics.minimumWidth, height: MainWindowMetrics.minimumHeight)
        window.contentMinSize = NSSize(width: MainWindowMetrics.minimumWidth, height: 360)
        window.titleVisibility = .visible
        window.tabbingMode = .preferred
        window.collectionBehavior = [.fullScreenPrimary]
        window.isRestorable = false
        window.delegate = self
        configureContents()
        configureCallbacks()
        installKeyMonitor()
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(volumesChanged(_:)),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(volumesChanged(_:)),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(volumeWillUnmount(_:)),
            name: NSWorkspace.willUnmountNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(viewSettingsChanged),
            name: .wayfinderViewSettingsChanged,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(folderAccessChanged),
            name: .wayfinderFolderAccessChanged,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func start(awaitingAccessRestore: Bool) {
        refreshSidebar()
        if awaitingAccessRestore {
            window?.subtitle = "Home"
            breadcrumb.show(
                segments: pathResolver.breadcrumbSegments(for: homeURL),
                currentURL: homeURL,
                resolver: pathResolver
            )
            fileList.beginLoading()
            refreshChrome()
        } else {
            loadCurrent(restore: history.current)
        }
    }

    func reloadAfterAccessRestore() {
        loadCurrent(restore: history.current)
    }

    @objc func goBack(_ sender: Any?) {
        guard history.canGoBack else { return }
        diskTransition = .jump
        capturePresentation()
        _ = history.goBack()
        loadCurrent(restore: history.current)
    }

    @objc func goForward(_ sender: Any?) {
        guard history.canGoForward else { return }
        diskTransition = .jump
        capturePresentation()
        _ = history.goForward()
        loadCurrent(restore: history.current)
    }

    @objc func goUp(_ sender: Any?) {
        guard history.current.url.canonicalForNavigation.path != "/" else { return }
        diskTransition = .ascend
        capturePresentation()
        guard history.goUp() != nil else { return }
        loadCurrent(restore: history.current)
    }

    @objc func goHome(_ sender: Any?) {
        openFolder(homeURL)
    }

    @objc func openSelected(_ sender: Any?) {
        guard let item = fileList.primarySelectedItem else { return }
        if item.sortsAsFolder {
            openFolder(item.url)
        } else {
            openItem(item)
        }
    }

    @objc func beginPathEditing(_ sender: Any?) {
        breadcrumb.beginEditing(path: pathResolver.editablePath(for: history.current.url))
    }

    @objc func beginFilter(_ sender: Any?) {
        guard viewMode == .list else { return }
        fileList.beginFilter()
    }

    @objc func toggleHiddenFiles(_ sender: Any?) {
        settings.showHiddenFiles.toggle()
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: settings)
    }

    @objc func toggleFoldersOnTop(_ sender: Any?) {
        settings.updateEffective(for: history.current.url) { $0.foldersOnTop.toggle() }
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: settings)
    }

    @objc func sortByMenu(_ sender: NSMenuItem) {
        guard let key = WayfinderMenuTag.sortKey(for: sender.tag) else { return }
        settings.updateEffective(for: history.current.url) { preferences in
            if preferences.sortKey == key {
                preferences.ascending.toggle()
            } else {
                preferences.sortKey = key
                preferences.ascending = key.preferredInitialAscending
            }
        }
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: settings)
    }

    @objc func rememberFolderView(_ sender: Any?) {
        settings.setOverride(settings.preferences(for: history.current.url), for: history.current.url)
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: settings)
    }

    @objc func useDefaultFolderView(_ sender: Any?) {
        settings.clearOverride(for: history.current.url)
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: settings)
    }

    @objc func showAsList(_ sender: Any?) {
        setViewMode(.list)
    }

    @objc func toggleDiskSpace(_ sender: Any?) {
        setViewMode(viewMode == .disk ? .list : .disk)
    }

    @objc func reload(_ sender: Any?) {
        if viewMode == .disk {
            forceDiskScan = true
            diskTransition = .rescan
        }
        reloadCurrent()
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(goBack(_:)):
            return history.canGoBack
        case #selector(goForward(_:)):
            return history.canGoForward
        case #selector(goUp(_:)):
            return history.current.url.canonicalForNavigation.path != "/"
        case #selector(toggleHiddenFiles(_:)):
            menuItem.state = settings.showHiddenFiles ? .on : .off
            return true
        case #selector(toggleFoldersOnTop(_:)):
            menuItem.state = settings.preferences(for: history.current.url).foldersOnTop ? .on : .off
            return true
        case #selector(sortByMenu(_:)):
            let preferences = settings.preferences(for: history.current.url)
            if let key = WayfinderMenuTag.sortKey(for: menuItem.tag) {
                menuItem.state = preferences.sortKey == key ? .on : .off
            }
            return true
        case #selector(useDefaultFolderView(_:)):
            return settings.hasOverride(for: history.current.url)
        case #selector(showAsList(_:)):
            menuItem.state = viewMode == .list ? .on : .off
            return true
        case #selector(toggleDiskSpace(_:)):
            menuItem.state = viewMode == .disk ? .on : .off
            return true
        case #selector(newFolder(_:)):
            return canMutateCurrentFolder
        case #selector(openSelected(_:)), #selector(quickLookSelection(_:)), #selector(copyPath(_:)), #selector(revealInFinder(_:)):
            return hasFileSelection || viewMode == .disk
        case #selector(renameSelection(_:)):
            return viewMode == .list && fileList.selectedItems.count == 1 && canMutateCurrentFolder && !fileList.isRenaming
        case #selector(beginFilter(_:)):
            return viewMode == .list && fileList.isBrowsing
        case #selector(duplicateSelection(_:)), #selector(trashSelection(_:)):
            return viewMode == .list && hasFileSelection && canMutateCurrentFolder
        case #selector(cut(_:)), #selector(copy(_:)):
            if isEditingText { return true }
            return viewMode == .list && hasFileSelection
        case #selector(paste(_:)), #selector(pasteAndMove(_:)):
            if isEditingText { return true }
            return canMutateCurrentFolder && canPasteFiles
        default:
            return true
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu.title == "Open With" else { return }
        menu.removeAllItems()
        guard let item = fileList.primarySelectedItem else {
            let empty = menu.addItem(withTitle: "No Applications", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            return
        }
        let apps = FileOpening.applications(toOpen: item.url)
        for appURL in apps {
            let title = FileManager.default.displayName(atPath: appURL.path)
            let entry = menu.addItem(withTitle: title, action: #selector(openWithApp(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = appURL
            entry.image = NSWorkspace.shared.icon(forFile: appURL.path)
            entry.image?.size = NSSize(width: 16, height: 16)
        }
        if !apps.isEmpty {
            menu.addItem(.separator())
        }
        let other = menu.addItem(withTitle: "Other…", action: #selector(openWithOther(_:)), keyEquivalent: "")
        other.target = self
    }

    func windowWillClose(_ notification: Notification) {
        loadCancellation.cancel()
        fileOperationCancellation.cancel()
        cancelDiskScan()
        watcher.stop()
        fileList.cancelIconLoads()
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(window as Any)
        onClose?()
    }

    override func showWindow(_ sender: Any?) {
        ensureDefaultFrame()
        super.showWindow(sender)
        ensureDefaultFrame()
    }

    private static var skipsAutosave: Bool {
        LaunchFlags.skipsAutosave
    }

    var isTransferInFlight: Bool { fileOperationInFlight }

    /// Assigning the split view as `contentViewController` collapses the frame
    /// to `minSize` (the 780-wide window that clipped Size and Kind). Put the
    /// designed frame back after that. A frame the user already saved under the
    /// v2 autosave name is kept; UI tests always get the default.
    private func ensureDefaultFrame() {
        applyDesiredFrame()
        pinSidebarIfNeeded()
        guard !scheduledFrameLock else { return }
        scheduledFrameLock = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyDesiredFrame()
            self.pinSidebarIfNeeded()
            self.installAutosaveIfNeeded()
        }
    }

    private func applyDesiredFrame() {
        guard let window else { return }
        if let frameToRestore {
            window.setFrame(frameToRestore, display: false)
            return
        }
        applyDefaultFrame()
    }

    private static func savedFrame() -> NSRect? {
        guard let value = UserDefaults.standard.string(forKey: "NSWindow Frame \(frameAutosaveName)") else {
            return nil
        }
        let rect = NSRectFromString(value)
        guard rect.width >= MainWindowMetrics.minimumWidth,
              rect.height >= MainWindowMetrics.minimumHeight else {
            return nil
        }
        return rect
    }

    private func installAutosaveIfNeeded() {
        guard !didInstallAutosave, !Self.skipsAutosave, let window else { return }
        didInstallAutosave = true
        applyDesiredFrame()
        pinSidebarIfNeeded()
        window.setFrameAutosaveName(Self.frameAutosaveName)
        if let split = window.contentViewController as? NSSplitViewController {
            split.splitView.autosaveName = Self.splitAutosaveName
        }
        applyDesiredFrame()
        pinSidebarIfNeeded()
    }

    private func applyDefaultFrame() {
        guard let window else { return }
        var size = NSSize(width: MainWindowMetrics.defaultWidth, height: MainWindowMetrics.defaultHeight)
        var screenshotSize = false
        #if DEBUG
        if let screenshot = ScreenshotLaunch.contentSize {
            size = screenshot
            screenshotSize = true
        }
        #endif
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
        if let visible, !screenshotSize {
            size.width = min(size.width, max(visible.width, MainWindowMetrics.minimumWidth))
            size.height = min(size.height, max(visible.height, MainWindowMetrics.minimumHeight))
        }
        var frame = window.frame
        frame.size = size
        if let visible {
            frame.origin.x = visible.midX - size.width / 2
            frame.origin.y = visible.midY - size.height / 2
        }
        window.setFrame(frame, display: false)
    }

    private static var hasSavedSplit: Bool {
        UserDefaults.standard.dictionaryRepresentation().keys.contains { $0.contains(splitAutosaveName) }
    }

    private func pinSidebarIfNeeded() {
        guard shouldPinSidebar else { return }
        pinSidebarWidth()
    }

    private func pinSidebarWidth() {
        guard let split = window?.contentViewController as? NSSplitViewController else { return }
        let width = min(MainWindowMetrics.sidebarWidth, MainWindowMetrics.sidebarMaximum)
        split.splitView.setPosition(width, ofDividerAt: 0)
    }

    private func configureContents() {
        guard let window else { return }
        let split = NSSplitViewController()
        split.splitView.isVertical = true
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = MainWindowMetrics.sidebarMinimum
        sidebarItem.maximumThickness = MainWindowMetrics.sidebarMaximum
        sidebarItem.canCollapse = true
        let contentItem = NSSplitViewItem(viewController: browser)
        contentItem.minimumThickness = MainWindowMetrics.contentMinimum
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(contentItem)
        split.view.frame = NSRect(
            x: 0,
            y: 0,
            width: MainWindowMetrics.defaultWidth,
            height: MainWindowMetrics.defaultHeight
        )
        window.contentViewController = split

        breadcrumb.frame = NSRect(x: 0, y: 0, width: 800, height: 36)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = breadcrumb
        accessory.layoutAttribute = .bottom
        accessory.fullScreenMinHeight = 36
        window.addTitlebarAccessoryViewController(accessory)
        toolbarController.install(on: window)
        if let openWith = NSApp.mainMenu?.item(withTitle: "File")?.submenu?.item(withTag: WayfinderMenuTag.openWith)?.submenu {
            openWith.delegate = self
        }

        if let wayfinderWindow = window as? WayfinderWindow {
            wayfinderWindow.onSideBack = { [weak self] in self?.goBack(nil) }
            wayfinderWindow.onSideForward = { [weak self] in self?.goForward(nil) }
            wayfinderWindow.installUITestSideButtonMonitor()
        }
    }

    private func configureCallbacks() {
        toolbarController.onBack = { [weak self] in self?.goBack(nil) }
        toolbarController.onForward = { [weak self] in self?.goForward(nil) }
        toolbarController.onUp = { [weak self] in self?.goUp(nil) }
        toolbarController.onHome = { [weak self] in self?.goHome(nil) }
        toolbarController.onToggleHidden = { [weak self] in self?.toggleHiddenFiles(nil) }
        toolbarController.onViewMode = { [weak self] disk in
            self?.setViewMode(disk ? .disk : .list)
        }
        sunburst.onOpenFolder = { [weak self] url in
            self?.openFolder(url, transition: .drill(url))
        }
        sunburst.onGoUp = { [weak self] in self?.goUp(nil) }
        sunburst.onReveal = { [weak self] url, selectItem in
            self?.reveal(url, selectItem: selectItem)
        }
        sunburst.onQuickLook = { [weak self] url in self?.quickLookURL(url) }
        sunburst.onTrash = { [weak self] url in self?.moveToTrash([url]) }
        sunburst.onCancel = { [weak self] in self?.cancelDiskScan() }
        sunburst.onRescan = { [weak self] in self?.reload(nil) }
        sunburst.homeURL = homeURL
        sunburst.onGrant = { [weak self] in self?.requestGrant() }
        sunburst.onLeaveLocation = { [weak self] in self?.leaveCurrentLocation() }

        sidebar.onSelect = { [weak self] url in
            self?.openFolder(url)
        }
        sidebar.onDrop = { [weak self] urls, destination, copy in
            self?.transfer(urls, into: destination, copy: copy)
        }
        fileList.attachQuickLook(quickLook)
        fileList.returnKeyBehavior = settings.returnKeyBehavior
        fileList.onOpen = { [weak self] item in
            self?.openItem(item)
        }
        fileList.onQuickLook = { [weak self] in
            self?.quickLookSelection(nil)
        }
        fileList.onTrash = { [weak self] in
            self?.trashSelection(nil)
        }
        fileList.onRenameCommit = { [weak self] item, name in
            self?.commitRename(item, to: name)
        }
        fileList.onCancelFileOperation = { [weak self] in
            self?.cancelFileOperation()
        }
        fileList.onRenameEnded = { [weak self] in
            guard let self, self.pendingReload else { return }
            self.pendingReload = false
            self.reloadCurrent()
        }
        fileList.onContextMenu = { [weak self] item in
            self?.contextMenu(for: item)
        }
        fileList.onDrop = { [weak self] urls, destination, copy in
            self?.transfer(urls, into: destination, copy: copy)
        }
        fileList.onSpringOpen = { [weak self] item in
            self?.openFolder(item.url)
        }
        fileList.onSelectionChange = { [weak self] items in
            self?.quickLook.updateIfVisible(items.map(\.url))
        }
        fileList.onSortChange = { [weak self] key, ascending in
            guard let self else { return }
            if self.fileList.isRenaming || self.pendingRenameURL != nil {
                self.pendingReload = true
                return
            }
            self.capturePresentation()
            self.settings.updateEffective(for: self.history.current.url) { preferences in
                preferences.sortKey = key
                preferences.ascending = ascending
            }
            self.applySort(restore: self.history.current)
            NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: self.settings)
        }
        fileList.onGrant = { [weak self] in self?.requestGrant() }
        fileList.onRetry = { [weak self] in self?.reloadCurrent() }
        fileList.onCancelLoad = { [weak self] in self?.cancelCurrentLoad() }
        fileList.onLeaveLocation = { [weak self] in self?.leaveCurrentLocation() }

        breadcrumb.onSelect = { [weak self] url in
            self?.openFolder(url)
        }
        breadcrumb.onDrop = { [weak self] urls, destination, copy in
            self?.transfer(urls, into: destination, copy: copy)
        }
        breadcrumb.onSubmit = { [weak self] text in
            self?.submitPath(text)
        }
        breadcrumb.onCancel = { [weak self] in
            guard let self else { return }
            self.breadcrumb.show(
                segments: self.pathResolver.breadcrumbSegments(for: self.history.current.url),
                currentURL: self.history.current.url,
                resolver: self.pathResolver
            )
            self.fileList.focusList()
        }
        breadcrumb.folderNames = { [weak self] url in
            guard let self else { return [] }
            return (try? await self.fileAccess.childFolderNames(in: url, cancellation: IOCancellation())) ?? []
        }
    }

    private func installKeyMonitor() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            return self.handleKey(event)
        }
        if let monitor {
            monitors.append(monitor)
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let raw = event.characters ?? ""
        let editing = window?.firstResponder is NSTextView

        if chars == "f", flags == [.command], viewMode == .list {
            fileList.beginFilter()
            return nil
        }
        if event.keyCode == 53, fileList.isFilterVisible, !quickLook.isVisible {
            fileList.clearFilter()
            return nil
        }
        if let chord = KeyChord(event: event), let action = shortcuts.action(matching: chord) {
            if action == .editPath {
                beginPathEditing(nil)
                return nil
            }
            if action == .rename {
                if editing { return event }
                renameSelection(nil)
                return nil
            }
            if editing, !chord.command {
                return event
            }
            performNavigation(action)
            return nil
        }
        // Escape is key code 53. NSEvent.SpecialKey has no escape case.
        if breadcrumb.isEditing, event.keyCode == 53 {
            breadcrumb.cancelEditing()
            return nil
        }
        if event.keyCode == 53, !quickLook.isVisible, fileList.isLoading {
            cancelCurrentLoad()
            return nil
        }
        if event.keyCode == 53, !quickLook.isVisible, fileOperationInFlight {
            cancelFileOperation()
            return nil
        }
        if editing {
            return event
        }
        if event.keyCode == 53, clipboard.hasPendingCut, !quickLook.isVisible {
            cancelPendingCut()
            return nil
        }
        if chars == "n", flags == [.command, .shift] {
            newFolder(nil)
            return nil
        }
        if (chars == "." || raw == ">"), flags == [.command, .shift] {
            toggleHiddenFiles(nil)
            return nil
        }
        if event.keyCode == 96, flags.isEmpty {
            reload(nil)
            return nil
        }
        if raw == " ", flags.isEmpty {
            if viewMode == .disk, let url = sunburst.quickLookTarget() {
                presentQuickLook([url], from: sunburst.canvasView)
            } else if viewMode == .list {
                quickLookSelection(nil)
            }
            return nil
        }
        if event.specialKey == .carriageReturn || event.specialKey == .enter,
           flags.isEmpty,
           viewMode == .list,
           window?.firstResponder is FileListTableView {
            switch FileListKeyboard.actionForReturn(
                behavior: settings.returnKeyBehavior,
                hasSelection: fileList.primarySelectedItem != nil,
                isRenaming: fileList.isRenaming
            ) {
            case .openSelection:
                openSelected(nil)
                return nil
            case .renameSelection:
                renameSelection(nil)
                return nil
            case .none:
                break
            }
        }
        return event
    }

    private func openFolder(_ url: URL, transition: SunburstTransition = .jump) {
        diskTransition = transition
        let canonical = url.canonicalForNavigation
        if canonical.representsSameLocation(as: history.current.url) {
            reloadCurrent()
            return
        }
        capturePresentation()
        disconnectedLocation = nil
        fileList.clearFilter(focusList: false)
        history.navigate(to: NavigationSnapshot(url: canonical))
        loadCurrent(restore: history.current)
    }

    private func reloadCurrent() {
        if fileList.isRenaming {
            pendingReload = true
            return
        }
        capturePresentation()
        loadCurrent(restore: history.current)
    }

    private func loadCurrent(restore: NavigationSnapshot?) {
        let url = history.current.url
        if fileList.currentFolderURL?.representsSameLocation(as: url) != true {
            fileList.clearFilter(focusList: false)
        }
        loadToken += 1
        let token = loadToken
        loadCancellation.cancel()
        loadCancellation = IOCancellation()
        let cancellation = loadCancellation
        fileList.cancelIconLoads()
        let segments = pathResolver.breadcrumbSegments(for: url)
        window?.subtitle = segments.last?.title ?? "Wayfinder"
        breadcrumb.show(segments: segments, currentURL: url, resolver: pathResolver)
        sidebar.select(url: url)
        refreshChrome()

        if fileAccess.accessStatus(for: url) == .needsGrant {
            allItems = []
            watcher.stop()
            cancelDiskScan()
            window?.representedURL = nil
            let title = grantTitle(for: url)
            let message = grantMessage(for: url)
            let buttonTitle = grantButtonTitle(for: url)
            fileList.showGrant(title: title, message: message, buttonTitle: buttonTitle)
            sunburst.showGrant(title: title, message: message, buttonTitle: buttonTitle)
            return
        }

        window?.representedURL = url
        fileList.currentFolderURL = url
        fileList.beginLoading()
        watchCurrentIfGranted()
        if viewMode == .disk {
            startDiskScan()
        } else {
            diskTransition = .jump
            forceDiskScan = false
            cancelDiskScan()
        }
        let access = fileAccess
        Task {
            let result: Result<[DirectoryItem], Error>
            do {
                result = .success(try await access.contents(of: url, includingHidden: true, cancellation: cancellation))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.loadToken else { return }
                switch result {
                case .success(let items):
                    self.allItems = items
                    self.applySort(restore: restore)
                    if let rename = self.pendingRenameURL {
                        self.startPendingRename(rename)
                    } else {
                        self.fileList.focusList()
                    }
                case .failure(let error):
                    self.watcher.stop()
                    self.present(error, for: url)
                }
            }
        }
    }

    /// `editColumn` right after a reload can miss the new row. Start rename on
    /// the next turn, and keep `pendingRenameURL` until the field actually opens.
    private func startPendingRename(_ url: URL) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let pending = self.pendingRenameURL, pending.representsSameLocation(as: url) || pending.lastPathComponent == url.lastPathComponent else {
                return
            }
            if self.fileList.beginRename(pending) {
                self.pendingRenameURL = nil
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, let pending = self.pendingRenameURL else { return }
                if self.fileList.beginRename(pending) {
                    self.pendingRenameURL = nil
                } else {
                    self.fileList.focusList()
                }
            }
        }
    }

    private func applySort(restore: NavigationSnapshot?) {
        if fileList.isRenaming {
            pendingReload = true
            return
        }
        let preferences = settings.preferences(for: history.current.url)
        let sorter = DirectorySorter(
            foldersOnTop: preferences.foldersOnTop,
            key: preferences.sortKey,
            ascending: preferences.ascending,
            includeHidden: settings.showHiddenFiles
        )
        fileList.display(
            items: sorter.sort(allItems),
            sortKey: preferences.sortKey,
            ascending: preferences.ascending
        )
        if let restore {
            fileList.restore(
                selected: restore.selectedItemURLs,
                scroll: restore.scrollOffset,
                scrollSelectionIntoView: restore.scrollsSelectionIntoView
            )
        }
        refreshCutAppearance()
        refreshChrome()
    }

    private func present(_ error: Error, for url: URL) {
        if let accessError = error as? FileAccessError, case .needsGrant = accessError {
            window?.representedURL = nil
            fileList.showGrant(title: grantTitle(for: url), message: grantMessage(for: url), buttonTitle: grantButtonTitle(for: url))
            sunburst.showGrant(title: grantTitle(for: url), message: grantMessage(for: url), buttonTitle: grantButtonTitle(for: url))
            return
        }
        let name = locationName(for: url)
        if let accessError = error as? FileAccessError {
            switch accessError {
            case .unresponsive:
                showLocationIssue(.unresponsive, url: url, name: name)
                return
            case .cancelled:
                showLocationIssue(.cancelled, url: url, name: name)
                return
            default:
                break
            }
        }
        if VolumePath.isExternal(url) {
            showLocationIssue(.unresponsive, url: url, name: name)
            return
        }
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        fileList.showFailure(message)
        sunburst.showFailure(message)
    }

    private func showLocationIssue(_ kind: LocationStatusKind, url: URL, name: String) {
        fileList.showLocationIssue(kind, locationName: name)
        sunburst.showLocationIssue(kind, locationName: name)
        if kind == .disconnected {
            disconnectedLocation = RememberedVolumeLocation.capture(folder: url)
        }
    }

    private func locationName(for url: URL) -> String {
        let name = url.lastPathComponent
        return name.isEmpty ? url.path : name
    }

    private func cancelCurrentLoad() {
        loadToken += 1
        loadCancellation.cancel()
        cancelDiskScan()
        fileList.cancelIconLoads()
        showLocationIssue(.cancelled, url: history.current.url, name: locationName(for: history.current.url))
    }

    private func leaveCurrentLocation() {
        disconnectedLocation = nil
        goHome(nil)
    }

    private func watchCurrentIfGranted() {
        let url = history.current.url
        guard fileAccess.accessStatus(for: url) == .granted else {
            watcher.stop()
            return
        }
        watcher.watch(url) { [weak self] in
            DispatchQueue.main.async {
                self?.reloadCurrent()
            }
        }
    }

    private func requestGrant() {
        let pending = history.current.url
        let directory = HomeFolderOnboarding.openPanelDirectory(pending: pending, home: homeURL)
        let message = pending.representsSameLocation(as: homeURL)
            ? FolderAccessPanel.homeMessage()
            : FolderAccessPanel.folderMessage()
        FolderAccessPanel.present(from: window, directory: directory, message: message) { [weak self] picked in
            guard let self, let picked else { return }
            do {
                try self.fileAccess.grant(picked)
                NotificationCenter.default.post(name: .wayfinderFolderAccessChanged, object: self.fileAccess)
                if PathCoverage.covers(root: picked, candidate: pending) {
                    if pending.representsSameLocation(as: self.history.current.url) {
                        self.reloadCurrent()
                    } else {
                        self.openFolder(pending)
                    }
                } else {
                    self.openFolder(picked)
                }
            } catch {
                self.fileList.showFailure(error.localizedDescription)
            }
        }
    }

    private func submitPath(_ text: String) {
        let url = pathResolver.resolve(text, relativeTo: history.current.url)
        Task { [weak self] in
            guard let self else { return }
            let folder = await self.fileAccess.folderExists(at: url)
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            let fileExists = exists && !isDirectory.boolValue
            let outcome = PathSubmission.outcome(
                resolved: url,
                access: self.fileAccess.accessStatus(for: url),
                folderExists: folder,
                fileExists: fileExists
            )
            DispatchQueue.main.async {
                switch outcome {
                case .openFolder(let destination), .requestGrant(let destination):
                    self.openFolder(destination)
                case .openFile(let file):
                    self.breadcrumb.show(
                        segments: self.pathResolver.breadcrumbSegments(for: self.history.current.url),
                        currentURL: self.history.current.url,
                        resolver: self.pathResolver
                    )
                    _ = FileOpening.open(file)
                    self.fileList.focusList()
                case .missing:
                    self.breadcrumb.show(
                        segments: self.pathResolver.breadcrumbSegments(for: self.history.current.url),
                        currentURL: self.history.current.url,
                        resolver: self.pathResolver
                    )
                    self.fileList.focusList()
                }
            }
        }
    }

    private func performNavigation(_ action: NavigationAction) {
        switch action {
        case .back:
            goBack(nil)
        case .forward:
            goForward(nil)
        case .up:
            goUp(nil)
        case .home:
            goHome(nil)
        case .editPath:
            beginPathEditing(nil)
        case .openSelection:
            openSelected(nil)
        case .rename:
            renameSelection(nil)
        }
    }

    private func capturePresentation() {
        let presentation = fileList.presentation()
        history.updatePresentation(selectedItemURLs: presentation.selected, scrollOffset: presentation.scroll)
    }

    private func refreshSidebar() {
        sidebar.setPlaces(places, volumes: fixtureVolumes)
        sidebar.select(url: history.current.url)
        sidebarVolumeToken += 1
        let token = sidebarVolumeToken
        #if DEBUG
        if ScreenshotLaunch.isActive {
            return
        }
        #endif
        Task { [weak self] in
            var volumes = await Self.loadMountedVolumes()
            DispatchQueue.main.async {
                guard let self, token == self.sidebarVolumeToken else { return }
                volumes.append(contentsOf: self.fixtureVolumes)
                self.sidebar.setPlaces(self.places, volumes: volumes)
                self.sidebar.select(url: self.history.current.url)
            }
        }
    }

    private var fixtureVolumes: [(name: String, url: URL)] {
        #if DEBUG
        if ScreenshotLaunch.isActive {
            var volumes = [ScreenshotDemo.macintoshHD(home: homeURL)]
            if let travel = ScreenshotDemo.travelVolume() {
                volumes.append(travel)
            }
            return volumes
        }
        guard LaunchFlags.uiTesting else { return [] }
        return [(DemoFixture.externalDiskName, homeURL.appendingPathComponent(DemoFixture.externalDiskName))]
        #else
        return []
        #endif
    }

    private static func loadMountedVolumes() async -> [(name: String, url: URL)] {
        do {
            let listed = try await FileIOExecutor.shared.perform(
                volumeKey: "volumes",
                timeout: 3,
                cancellation: IOCancellation()
            ) {
                VolumeCatalog.mountedVolumes()
            }
            return listed.map { ($0.name, $0.url) }
        } catch {
            return []
        }
    }

    private var places: [SidebarPlace] {
        var items = [
            SidebarPlace(title: "Home", symbol: "house.fill", url: homeURL, accessibilityIdentifier: "sidebar.Home"),
            SidebarPlace(title: "Desktop", symbol: "desktopcomputer", url: homeURL.appendingPathComponent("Desktop"), accessibilityIdentifier: "sidebar.Desktop"),
            SidebarPlace(title: "Documents", symbol: "folder.fill", url: homeURL.appendingPathComponent("Documents"), accessibilityIdentifier: "sidebar.Documents"),
            SidebarPlace(title: "Downloads", symbol: "arrow.down.circle", url: homeURL.appendingPathComponent("Downloads"), accessibilityIdentifier: "sidebar.Downloads")
        ]
        #if DEBUG
        if ScreenshotLaunch.isActive {
            return items
        }
        #endif
        items.append(SidebarPlace(title: "Applications", symbol: "square.grid.2x2", url: URL(fileURLWithPath: "/Applications"), accessibilityIdentifier: "sidebar.Applications"))
        return items
    }

    private func refreshChrome() {
        toolbarController.setEnabled(
            back: history.canGoBack,
            forward: history.canGoForward,
            up: history.current.url.canonicalForNavigation.path != "/",
            hiddenShown: settings.showHiddenFiles
        )
        toolbarController.setDiskSpaceSelected(viewMode == .disk)
    }

    private func setViewMode(_ mode: BrowserViewMode) {
        guard viewMode != mode else {
            toolbarController.setDiskSpaceSelected(mode == .disk)
            return
        }
        viewMode = mode
        toolbarController.setDiskSpaceSelected(mode == .disk)
        browser.show(mode)
        if mode == .disk {
            if fileAccess.accessStatus(for: history.current.url) == .needsGrant {
                sunburst.showGrant(
                    title: grantTitle(for: history.current.url),
                    message: grantMessage(for: history.current.url),
                    buttonTitle: grantButtonTitle(for: history.current.url)
                )
            } else {
                diskTransition = .instant
                startDiskScan()
            }
            sunburst.focus()
        } else {
            fileList.focusList()
        }
    }

    private func startDiskScan() {
        let url = history.current.url
        let transition = diskTransition
        let force = forceDiskScan
        diskTransition = .jump
        forceDiskScan = false
        guard fileAccess.accessStatus(for: url) == .granted else {
            sunburst.showGrant(title: grantTitle(for: url), message: grantMessage(for: url), buttonTitle: grantButtonTitle(for: url))
            return
        }
        if !force, let cached = diskScanner.instantSnapshot(for: url) {
            sunburst.setScanning(false)
            sunburst.show(snapshot: cached, transition: transition == .rescan ? .instant : transition)
            activeDiskURL = nil
            return
        }
        if !force, activeDiskURL?.representsSameLocation(as: url) == true {
            sunburst.setScanning(true)
            return
        }
        diskScanToken += 1
        let token = diskScanToken
        activeDiskURL = url
        if force {
            diskScanner.invalidate(url)
        }
        let animateRescan = force && sunburst.isShowing(url)
        sunburst.setScanning(true)
        diskScanTask?.cancel()
        diskScanner.cancel()
        let stream = diskScanner.scan(root: url)
        diskScanTask = Task { [weak self] in
            for await snapshot in stream {
                if Task.isCancelled { break }
                DispatchQueue.main.async {
                    guard let self, token == self.diskScanToken else { return }
                    if snapshot.timedOut {
                        self.sunburst.setScanning(false)
                        self.activeDiskURL = nil
                        self.showLocationIssue(.unresponsive, url: url, name: self.locationName(for: url))
                        return
                    }
                    if snapshot.wasCancelled {
                        self.sunburst.setScanning(false)
                        if self.activeDiskURL?.representsSameLocation(as: url) == true {
                            self.activeDiskURL = nil
                        }
                        return
                    }
                    if snapshot.rootIsMissing {
                        self.sunburst.showFailure("This folder can't be read.")
                        self.sunburst.setScanning(false)
                        self.activeDiskURL = nil
                        return
                    }
                    self.sunburst.noteScanProgress(snapshot.scannedEntryCount)
                    if snapshot.isComplete {
                        self.activeDiskURL = nil
                        self.sunburst.setScanning(false)
                        let style: SunburstTransition = animateRescan ? .rescan : transition
                        self.sunburst.show(snapshot: snapshot, transition: style)
                    } else if animateRescan {
                        return
                    } else {
                        self.sunburst.show(snapshot: snapshot, transition: transition)
                    }
                }
            }
        }
    }

    private func cancelDiskScan() {
        diskScanToken += 1
        activeDiskURL = nil
        diskScanTask?.cancel()
        diskScanTask = nil
        diskScanner.cancel()
        sunburst.setScanning(false)
    }

    private func reveal(_ url: URL, selectItem: Bool) {
        if !selectItem {
            setViewMode(.list)
            if !url.representsSameLocation(as: history.current.url) {
                openFolder(url)
            } else {
                fileList.focusList()
            }
            return
        }
        let parent = url.deletingLastPathComponent().canonicalForNavigation
        viewMode = .list
        toolbarController.setDiskSpaceSelected(false)
        browser.show(.list)
        if parent.representsSameLocation(as: history.current.url), fileList.isBrowsing {
            fileList.restore(selected: [url], scroll: 0, scrollSelectionIntoView: true)
            fileList.focusList()
            return
        }
        capturePresentation()
        history.navigate(to: NavigationSnapshot(
            url: parent,
            selectedItemURLs: [url],
            scrollOffset: 0,
            scrollsSelectionIntoView: true
        ))
        loadCurrent(restore: history.current)
    }

    private func quickLookURL(_ url: URL) {
        sunburst.prepareQuickLook(url)
        presentQuickLook([url], from: sunburst.canvasView)
    }

    private func grantTitle(for url: URL) -> String {
        if url.representsSameLocation(as: homeURL) {
            return "Allow Wayfinder to open your Home folder"
        }
        let name = url.lastPathComponent.isEmpty ? "this folder" : url.lastPathComponent
        return "Allow Wayfinder to open “\(name)”"
    }

    private func grantMessage(for url: URL) -> String {
        if url.representsSameLocation(as: homeURL) {
            return "One approval covers Desktop, Documents, and Downloads. Wayfinder only opens folders you choose."
        }
        return "Wayfinder needs permission to read this folder. Access stays on this Mac."
    }

    private func grantButtonTitle(for url: URL) -> String {
        HomeFolderOnboarding.grantButtonTitle(for: url, home: homeURL)
    }

    func reloadAfterFolderAccessChange() {
        refreshSidebar()
        loadCurrent(restore: history.current)
    }

    @objc private func volumeWillUnmount(_ notification: Notification) {
        handleVolumeDisappearance(notification)
    }

    @objc private func volumesChanged(_ notification: Notification) {
        refreshSidebar()
        if notification.name == NSWorkspace.didUnmountNotification {
            handleVolumeDisappearance(notification)
        } else if notification.name == NSWorkspace.didMountNotification {
            restoreAfterRemount(notification)
        }
    }

    private func mountedURL(from notification: Notification) -> URL? {
        if let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
            return url
        }
        if let path = notification.userInfo?["NSDevicePath"] as? String {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private func handleVolumeDisappearance(_ notification: Notification) {
        guard let volumeURL = mountedURL(from: notification) else { return }
        let current = history.current.url
        guard VolumePath.isOnVolume(folder: current, volumeRoot: volumeURL)
                || VolumePath.isolationKey(for: current) == volumeURL.standardizedFileURL.path else {
            return
        }
        loadToken += 1
        loadCancellation.cancel()
        cancelDiskScan()
        watcher.stop()
        fileList.cancelIconLoads()
        VolumeIdentityCache.shared.removeVolumes(under: volumeURL.standardizedFileURL.path)
        showLocationIssue(.disconnected, url: current, name: locationName(for: current))
    }

    private func restoreAfterRemount(_ notification: Notification) {
        guard let volumeURL = mountedURL(from: notification) else { return }
        guard let remembered = disconnectedLocation,
              VolumeReconnect.matches(remembered: remembered, mountedRoot: volumeURL) else {
            return
        }
        let restored = VolumeReconnect.restoredFolder(remembered: remembered, remountedRoot: volumeURL)
        Task { [weak self] in
            guard let self else { return }
            let exists = await self.fileAccess.folderExists(at: restored)
            DispatchQueue.main.async {
                let granted = self.fileAccess.accessStatus(for: restored) == .granted
                // Sandbox can hide a remounted folder until the bookmark is
                // started again. A grant screen is the right next step then.
                guard exists || granted || self.fileAccess.accessStatus(for: restored) == .needsGrant else {
                    return
                }
                self.disconnectedLocation = nil
                if restored.representsSameLocation(as: self.history.current.url) {
                    self.reloadCurrent()
                } else {
                    self.openFolder(restored)
                }
            }
        }
    }

    @objc private func viewSettingsChanged() {
        fileList.returnKeyBehavior = settings.returnKeyBehavior
        refreshChrome()
        guard fileAccess.accessStatus(for: history.current.url) == .granted else { return }
        if fileList.isRenaming || pendingRenameURL != nil {
            pendingReload = true
            return
        }
        capturePresentation()
        applySort(restore: history.current)
    }

    @objc private func folderAccessChanged() {
        reloadAfterFolderAccessChange()
    }

    private var canMutateCurrentFolder: Bool {
        viewMode == .list && fileList.isBrowsing && fileAccess.accessStatus(for: history.current.url) == .granted && !fileOperationInFlight
    }

    private var hasFileSelection: Bool {
        !fileList.selectedItems.isEmpty
    }

    private func openItem(_ item: DirectoryItem) {
        if item.sortsAsFolder {
            openFolder(item.url)
            return
        }
        if !FileOpening.open(item.url) {
            FileOperationAlert.message(
                "Couldn’t open “\(item.name)”",
                informative: "Wayfinder can open files inside folders you have granted. If this file is outside those folders, grant access first."
            )
        }
    }

    private func presentQuickLook(_ urls: [URL], from responder: NSResponder?) {
        quickLook.show(urls, focusing: responder, in: window)
    }

    @objc func newFolder(_ sender: Any?) {
        guard canMutateCurrentFolder else { return }
        let directory = history.current.url
        runFileOperation(accessing: [directory], showsProgress: false) {
            try await self.fileOperations.createUntitledFolder(
                in: directory,
                cancellation: self.fileOperationCancellation
            )
        } onSuccess: { created in
            self.registerCreatedUndo([created], name: "New Folder")
            self.pendingRenameURL = created
            self.reloadAfterMutation(select: [created])
        }
    }

    @objc func renameSelection(_ sender: Any?) {
        guard viewMode == .list, fileList.primarySelectedItem != nil else { return }
        fileList.beginRenameSelected()
    }

    @objc func duplicateSelection(_ sender: Any?) {
        let items = mutationTargets()
        guard !items.isEmpty, !fileOperationInFlight else { return }
        runFileOperation(accessing: items, showsProgress: true) {
            try await self.fileOperations.duplicate(
                items,
                cancellation: self.fileOperationCancellation,
                onProgress: { [weak self] progress in
                    DispatchQueue.main.async {
                        self?.showFileOperationProgressIfActive(progress)
                    }
                }
            )
        } onSuccess: { created in
            self.registerDuplicateUndo(originals: items, copies: created)
            self.reloadAfterMutation(select: created)
        }
    }

    @objc func trashSelection(_ sender: Any?) {
        moveToTrash(mutationTargets())
    }

    @objc func quickLookSelection(_ sender: Any?) {
        if viewMode == .disk, let url = sunburst.quickLookTarget() {
            presentQuickLook([url], from: sunburst.canvasView)
            return
        }
        let urls = fileList.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        fileList.focusList()
        presentQuickLook(urls, from: window?.firstResponder)
    }

    @objc func copyPath(_ sender: Any?) {
        let urls = selectionURLs()
        guard !urls.isEmpty else { return }
        #if DEBUG
        if ScreenshotDemo.isActive {
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(urls.map { ScreenshotDemo.displayPath(for: $0) }.joined(separator: "\n"), forType: .string)
            return
        }
        #endif
        FileOpening.copyPaths(urls)
    }

    @objc func revealInFinder(_ sender: Any?) {
        let urls = selectionURLs()
        guard !urls.isEmpty else { return }
        FileOpening.revealInFinder(urls)
    }

    @objc func openWithApp(_ sender: NSMenuItem) {
        guard let appURL = sender.representedObject as? URL else { return }
        openSelection(withApplicationAt: appURL)
    }

    @objc func openWithOther(_ sender: Any?) {
        guard let application = FileOpening.chooseApplication() else { return }
        openSelection(withApplicationAt: application)
    }

    private func openSelection(withApplicationAt application: URL) {
        let selected = fileList.selectedItems
        let targets = selected.isEmpty ? [] : selected
        for item in targets {
            _ = FileOpening.open(item.url, withApplicationAt: application)
        }
    }

    @objc func undo(_ sender: Any?) {
        guard !fileOperationInFlight else { return }
        window?.undoManager?.undo()
    }

    @objc func redo(_ sender: Any?) {
        guard !fileOperationInFlight else { return }
        window?.undoManager?.redo()
    }

    /// File Cut. Text fields keep the standard responder action because the
    /// field editor is first responder and never reaches this method.
    @objc func cut(_ sender: Any?) {
        if isEditingText {
            NSApp.sendAction(#selector(NSTextView.cut(_:)), to: nil, from: sender)
            return
        }
        let urls = fileList.selectedItems.map(\.url)
        guard viewMode == .list, !urls.isEmpty else { return }
        clipboard.cut(urls)
        publishClipboardToPasteboard(urls)
        refreshCutAppearance()
    }

    @objc func copy(_ sender: Any?) {
        if isEditingText {
            NSApp.sendAction(#selector(NSTextView.copy(_:)), to: nil, from: sender)
            return
        }
        let urls = fileList.selectedItems.map(\.url)
        guard viewMode == .list, !urls.isEmpty else { return }
        clipboard.copy(urls)
        publishClipboardToPasteboard(urls)
        refreshCutAppearance()
    }

    @objc func paste(_ sender: Any?) {
        if isEditingText {
            NSApp.sendAction(#selector(NSTextView.paste(_:)), to: nil, from: sender)
            return
        }
        pasteFiles(forceMove: false)
    }

    @objc func pasteAndMove(_ sender: Any?) {
        if isEditingText { return }
        pasteFiles(forceMove: true)
    }

    private var isEditingText: Bool {
        window?.firstResponder is NSTextView
    }

    private var canPasteFiles: Bool {
        clipboard.hasItems || !DragPasteboard.fileURLs(from: .general).isEmpty
    }

    private func cancelPendingCut() {
        let cancelled = clipboard.pendingCutURLs
        guard clipboard.cancelPendingCut() else { return }
        restorePasteboardAfterCancelledCut(cancelled)
        refreshCutAppearance()
    }

    /// Escape must not leave the cancelled cut on the system pasteboard, or the
    /// next Paste copies those files. A copy from before the cut is put back.
    private func restorePasteboardAfterCancelledCut(_ cancelled: [URL]) {
        let board = NSPasteboard.general
        let current = DragPasteboard.fileURLs(from: board)
        let pasteboardStillHoldsCut = sameLocations(current, cancelled)
        guard pasteboardStillHoldsCut || current.isEmpty else { return }
        if clipboard.mode == .copy, clipboard.hasItems {
            publishClipboardToPasteboard(clipboard.urls)
        } else if pasteboardStillHoldsCut {
            board.clearContents()
        }
    }

    private func sameLocations(_ lhs: [URL], _ rhs: [URL]) -> Bool {
        lhs.count == rhs.count && lhs.allSatisfy { left in
            rhs.contains { $0.representsSameLocation(as: left) }
        }
    }

    private func refreshCutAppearance() {
        fileList.setPendingCutURLs(clipboard.pendingCutURLs)
    }

    private func publishClipboardToPasteboard(_ urls: [URL]) {
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects(urls as [NSURL])
    }

    private func pasteFiles(forceMove: Bool) {
        guard canMutateCurrentFolder else { return }
        adoptPasteboardIfNeeded()
        let urls: [URL]
        let mode: TransferMode
        if let clipboardMode = clipboard.transferMode(forceMove: forceMove) {
            urls = clipboard.urls
            mode = clipboardMode
        } else {
            urls = DragPasteboard.fileURLs(from: .general)
            mode = forceMove ? .move : .copy
        }
        guard !urls.isEmpty else { return }
        transfer(urls, into: history.current.url, copy: mode == .copy) { outcome in
            self.clipboard.notePasteOutcome(
                completedSources: outcome?.completed.map(\.source) ?? [],
                stopped: outcome?.stopped ?? true,
                mode: mode
            )
            self.refreshCutAppearance()
        }
    }

    /// If another app replaced the pasteboard, treat those files as a copy.
    private func adoptPasteboardIfNeeded() {
        let pasted = DragPasteboard.fileURLs(from: .general)
        guard !pasted.isEmpty else { return }
        if clipboard.hasItems {
            let same = clipboard.urls.count == pasted.count && zip(clipboard.urls, pasted).allSatisfy {
                $0.representsSameLocation(as: $1)
            }
            if same { return }
        }
        clipboard.copy(pasted)
        refreshCutAppearance()
    }

    private func commitRename(_ item: DirectoryItem, to name: String) {
        guard !fileOperationInFlight else { return }
        // Capture this before the async rename. By the time it finishes,
        // undo()/redo() has already returned and isUndoing is false.
        let reversing = window?.undoManager?.isUndoing == true || window?.undoManager?.isRedoing == true
        if reversing {
            let undoneURL = item.url.deletingLastPathComponent().appendingPathComponent(name)
            registerUndoInverse("Rename") { target in
                target.commitRename(
                    DirectoryItem(url: undoneURL, name: name, isDirectory: item.isDirectory, kind: item.kind),
                    to: item.name
                )
            }
        }
        runFileOperation(accessing: [item.url], showsProgress: false) {
            try await self.fileOperations.rename(
                item.url,
                to: name,
                cancellation: self.fileOperationCancellation
            )
        } onSuccess: { renamed in
            if !reversing {
                self.registerUndoInverse("Rename") { target in
                    target.commitRename(
                        DirectoryItem(url: renamed, name: name, isDirectory: item.isDirectory, kind: item.kind),
                        to: item.name
                    )
                }
            }
            self.fileList.applyCommittedRename(from: item.url, to: renamed)
            self.reloadAfterMutation(select: [renamed])
        } onFailure: { error in
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            FileOperationAlert.message("Can’t rename “\(item.name)”", informative: message)
            self.reloadAfterMutation(select: [item.url])
        }
    }

    private func moveToTrash(_ urls: [URL]) {
        guard !urls.isEmpty, !fileOperationInFlight else { return }
        if let blocked = urls.first(where: { fileAccess.accessStatus(for: $0.deletingLastPathComponent()) != .granted && fileAccess.accessStatus(for: $0) != .granted }) {
            FileOperationAlert.message("Can’t move “\(blocked.lastPathComponent)” to the Trash", informative: "Wayfinder needs permission to change this folder.")
            return
        }
        let removingCurrent = urls.contains { $0.representsSameLocation(as: history.current.url) }
        let reversing = window?.undoManager?.isUndoing == true || window?.undoManager?.isRedoing == true
        let result = UndoResultBox<[TrashRecord]>()
        if reversing {
            registerUndoInverse("Move to Trash") { target in
                guard let records = result.value else { return }
                target.restoreTrash(records)
            }
        }
        runFileOperation(accessing: urls, showsProgress: urls.count > 1) {
            try await self.fileOperations.trash(urls, cancellation: self.fileOperationCancellation)
        } onSuccess: { records in
            result.value = records
            if !reversing {
                self.registerUndoInverse("Move to Trash") { target in
                    target.restoreTrash(records)
                }
            }
            for url in urls {
                self.diskScanner.invalidate(url.deletingLastPathComponent())
            }
            if removingCurrent {
                self.forceDiskScan = true
                self.diskTransition = .ascend
                self.goUp(nil)
            } else {
                self.reloadAfterMutation(select: [])
            }
        }
    }

    private func restoreTrash(_ records: [TrashRecord]) {
        guard !fileOperationInFlight else { return }
        // Register redo while NSUndoManager is still inside undo(). A later
        // registration would land on the undo stack and Redo would do nothing.
        registerUndoInverse("Move to Trash") { target in
            target.moveToTrash(records.map(\.originalURL))
        }
        let urls = records.compactMap(\.trashedURL) + records.map(\.originalURL)
        runFileOperation(accessing: urls, showsProgress: false) {
            try await self.fileOperations.restore(records, cancellation: self.fileOperationCancellation)
        } onSuccess: { _ in
            self.reloadAfterMutation(select: records.map(\.originalURL))
        }
    }

    private func transfer(
        _ urls: [URL],
        into destination: URL,
        copy: Bool,
        completion: ((TransferOutcome?) -> Void)? = nil
    ) {
        if fileOperationInFlight {
            completion?(nil)
            return
        }
        if fileAccess.accessStatus(for: destination) != .granted {
            FileOperationAlert.message(
                "Can’t drop items here",
                informative: "Grant access to “\(destination.lastPathComponent)” before moving files into it."
            )
            completion?(nil)
            return
        }
        let applyAll = ConflictApplyAllBox()
        runFileOperation(accessing: urls + [destination], showsProgress: true) {
            try await self.fileOperations.transfer(
                urls,
                into: destination,
                mode: copy ? .copy : .move,
                cancellation: self.fileOperationCancellation,
                onProgress: { [weak self] progress in
                    DispatchQueue.main.async {
                        self?.showFileOperationProgressIfActive(progress)
                    }
                }
            ) { conflict in
                if let chosen = applyAll.value { return chosen }
                let remaining = urls.count > 1
                let answer = Self.conflictAnswer(name: conflict.existingName, applyToAllEnabled: remaining)
                let resolution: ConflictResolution
                switch answer.0 {
                case .keepBoth: resolution = .keepBoth
                case .replace: resolution = .replace
                case .stop: resolution = .stop
                }
                if answer.1 { applyAll.value = resolution }
                return resolution
            }
        } onSuccess: { outcome in
            if !outcome.completed.isEmpty {
                self.window?.undoManager?.registerUndo(withTarget: self) { target in
                    target.undoTransfer(outcome.completed)
                }
                self.window?.undoManager?.setActionName(copy ? "Copy" : "Move")
            }
            self.reloadAfterMutation(select: outcome.completed.map(\.destination))
            completion?(outcome)
        } onFailure: { error in
            self.presentOperationError(error)
            completion?(nil)
        }
    }

    private func undoTransfer(_ results: [TransferItemResult]) {
        guard !fileOperationInFlight else { return }
        registerUndoInverse(results.first?.mode == .copy ? "Copy" : "Move") { target in
            target.redoTransfer(results)
        }
        let urls = results.flatMap { [$0.source, $0.destination] }
        runFileOperation(accessing: urls, showsProgress: true) {
            try await self.fileOperations.undoTransfer(results, cancellation: self.fileOperationCancellation)
        } onSuccess: { _ in
            self.reloadAfterMutation(select: results.map(\.source))
        }
    }

    private func redoTransfer(_ results: [TransferItemResult]) {
        guard !fileOperationInFlight else { return }
        registerUndoInverse(results.first?.mode == .copy ? "Copy" : "Move") { target in
            target.undoTransfer(results)
        }
        // Recreate the same destinations by transferring again with Keep Both disabled;
        // destinations were unique when the first transfer finished.
        let urls = results.flatMap { [$0.source, $0.destination] }
        runFileOperation(accessing: urls, showsProgress: true) {
            for result in results {
                _ = try await self.fileOperations.transfer(
                    [result.source],
                    into: result.destination.deletingLastPathComponent(),
                    mode: result.mode,
                    cancellation: self.fileOperationCancellation
                ) { _ in .stop }
            }
        } onSuccess: { _ in
            self.reloadAfterMutation(select: results.map(\.destination))
        }
    }

    private func registerCreatedUndo(_ urls: [URL], name: String) {
        registerUndoInverse(name) { target in
            target.undoCreated(urls, name: name)
        }
    }

    private func registerDuplicateUndo(originals: [URL], copies: [URL]) {
        registerUndoInverse("Duplicate") { target in
            target.undoDuplicate(originals: originals, copies: copies)
        }
    }

    /// NSUndoManager treats `registerUndo` during `undo()` as Redo. Registering
    /// after the async filesystem work finishes is too late: the inverse lands
    /// on the undo stack and Redo does nothing.
    private func registerUndoInverse(_ name: String, _ handler: @escaping (MainWindowController) -> Void) {
        window?.undoManager?.registerUndo(withTarget: self, handler: handler)
        window?.undoManager?.setActionName(name)
    }

    private func undoCreated(_ urls: [URL], name: String) {
        guard !fileOperationInFlight else { return }
        registerUndoInverse(name) { target in
            target.redoCreated(urls, name: name)
        }
        runFileOperation(accessing: urls, showsProgress: false) {
            try await self.fileOperations.removeCreated(urls, cancellation: self.fileOperationCancellation)
        } onSuccess: { _ in
            self.reloadAfterMutation(select: [])
        }
    }

    private func undoDuplicate(originals: [URL], copies: [URL]) {
        guard !fileOperationInFlight else { return }
        registerUndoInverse("Duplicate") { target in
            target.redoDuplicate(originals: originals)
        }
        runFileOperation(accessing: copies, showsProgress: false) {
            try await self.fileOperations.removeCreated(copies, cancellation: self.fileOperationCancellation)
        } onSuccess: { _ in
            self.reloadAfterMutation(select: originals)
        }
    }

    private func redoCreated(_ urls: [URL], name: String) {
        guard name == "New Folder", let url = urls.first, !fileOperationInFlight else { return }
        registerCreatedUndo(urls, name: name)
        runFileOperation(accessing: [url], showsProgress: false) {
            try await self.fileOperations.createDirectory(at: url, cancellation: self.fileOperationCancellation)
        } onSuccess: { _ in
            self.reloadAfterMutation(select: urls)
        }
    }

    private func redoDuplicate(originals: [URL]) {
        guard !fileOperationInFlight else { return }
        let reversing = window?.undoManager?.isUndoing == true || window?.undoManager?.isRedoing == true
        let result = UndoResultBox<[URL]>()
        if reversing {
            registerUndoInverse("Duplicate") { target in
                guard let copies = result.value else { return }
                target.undoDuplicate(originals: originals, copies: copies)
            }
        }
        runFileOperation(accessing: originals, showsProgress: true) {
            try await self.fileOperations.duplicate(
                originals,
                cancellation: self.fileOperationCancellation,
                onProgress: { [weak self] progress in
                    DispatchQueue.main.async {
                        self?.showFileOperationProgressIfActive(progress)
                    }
                }
            )
        } onSuccess: { created in
            result.value = created
            if !reversing {
                self.registerDuplicateUndo(originals: originals, copies: created)
            }
            self.reloadAfterMutation(select: created)
        }
    }

    private final class UndoResultBox<T>: @unchecked Sendable {
        var value: T?
    }

    private func contextMenu(for item: DirectoryItem?) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let item {
            addMenuItem(menu, "Open", #selector(openSelected(_:)), enabled: true)
            let openWith = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: "Open With")
            submenu.delegate = self
            openWith.submenu = submenu
            menu.addItem(openWith)
            addMenuItem(menu, "Quick Look", #selector(quickLookSelection(_:)), enabled: true)
            menu.addItem(.separator())
            addMenuItem(menu, "Cut", #selector(cut(_:)), enabled: true)
            addMenuItem(menu, "Copy", #selector(copy(_:)), enabled: true)
            addMenuItem(menu, "Paste", #selector(paste(_:)), enabled: canMutateCurrentFolder && canPasteFiles)
            menu.addItem(.separator())
            addMenuItem(menu, "Rename", #selector(renameSelection(_:)), enabled: fileList.selectedItems.count == 1)
            addMenuItem(menu, "Duplicate", #selector(duplicateSelection(_:)), enabled: canMutateCurrentFolder)
            addMenuItem(menu, "Move to Trash", #selector(trashSelection(_:)), enabled: canMutateCurrentFolder)
            menu.addItem(.separator())
            addMenuItem(menu, "New Folder", #selector(newFolder(_:)), enabled: canMutateCurrentFolder)
            addMenuItem(menu, "Copy Path", #selector(copyPath(_:)), enabled: true)
            addMenuItem(menu, "Reveal in Finder", #selector(revealInFinder(_:)), enabled: true)
        } else {
            addMenuItem(menu, "Paste", #selector(paste(_:)), enabled: canMutateCurrentFolder && canPasteFiles)
            addMenuItem(menu, "New Folder", #selector(newFolder(_:)), enabled: canMutateCurrentFolder)
        }
        return menu
    }

    private func addMenuItem(_ menu: NSMenu, _ title: String, _ action: Selector, enabled: Bool) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
    }

    private func mutationTargets() -> [URL] {
        if viewMode == .disk, let url = sunburst.quickLookTarget() {
            return [url]
        }
        return fileList.selectedItems.map(\.url)
    }

    private func selectionURLs() -> [URL] {
        if viewMode == .disk, let url = sunburst.quickLookTarget() {
            return [url]
        }
        let selected = fileList.selectedItems.map(\.url)
        return selected.isEmpty ? [history.current.url] : selected
    }

    private func reloadAfterMutation(select: [URL]) {
        capturePresentation()
        history.updatePresentation(selectedItemURLs: select, scrollOffset: fileList.presentation().scroll)
        if viewMode == .disk {
            forceDiskScan = true
            diskTransition = .rescan
        }
        loadCurrent(restore: history.current)
    }

    private func presentOperationError(_ error: Error) {
        if let operation = error as? FileOperationError, operation == .cancelled {
            reloadAfterMutation(select: fileList.selectedItems.map(\.url))
            return
        }
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        FileOperationAlert.message("Couldn’t complete the file operation", informative: message)
        if viewMode == .disk {
            sunburst.showStatus(message)
        }
        reloadAfterMutation(select: fileList.selectedItems.map(\.url))
    }

    private func cancelFileOperation() {
        guard fileOperationInFlight else { return }
        fileOperationCancellation.cancel()
        fileOperationProgressWork?.cancel()
        fileOperationProgressWork = nil
        fileList.hideFileOperationProgress()
    }

    private func runFileOperation<T>(
        accessing urls: [URL],
        showsProgress: Bool,
        work: @escaping () async throws -> T,
        onSuccess: @escaping (T) -> Void,
        onFailure: ((Error) -> Void)? = nil
    ) {
        guard !fileOperationInFlight else { return }
        fileOperationInFlight = true
        fileOperationCancellation = IOCancellation()
        scopedAccessURLs = FileOpening.startAccessing(urls)
        if showsProgress {
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.fileOperationInFlight else { return }
                self.fileList.showFileOperationProgress(
                    FileOperationProgress(
                        verb: "Working",
                        currentName: "",
                        completedBytes: 0,
                        totalBytes: 0,
                        completedItems: 0,
                        totalItems: 0
                    )
                )
            }
            fileOperationProgressWork = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: workItem)
        }
        Task { [weak self] in
            guard let self else { return }
            let result: Result<T, Error>
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                self.finishFileOperation()
                switch result {
                case .success(let value):
                    onSuccess(value)
                case .failure(let error):
                    if let onFailure {
                        onFailure(error)
                    } else {
                        self.presentOperationError(error)
                    }
                }
            }
        }
    }

    private func showFileOperationProgressIfActive(_ progress: FileOperationProgress) {
        guard fileOperationInFlight, !fileOperationCancellation.isCancelled else { return }
        fileList.showFileOperationProgress(progress)
    }

    private func finishFileOperation() {
        fileOperationProgressWork?.cancel()
        fileOperationProgressWork = nil
        fileList.hideFileOperationProgress()
        FileOpening.stopAccessing(scopedAccessURLs)
        scopedAccessURLs = []
        fileOperationInFlight = false
    }

    private final class ConflictApplyAllBox: @unchecked Sendable {
        var value: ConflictResolution?
    }

    #if DEBUG
    func prepareScreenshotScene(_ scene: ScreenshotScene) {
        switch scene {
        case .list:
            seedScreenshotHistory(through: [
                homeURL.appendingPathComponent("Documents", isDirectory: true),
                ScreenshotDemo.listFolder(in: homeURL)
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                self.fileList.restore(
                    selected: [ScreenshotDemo.listSelection(in: self.homeURL)],
                    scroll: 0,
                    scrollSelectionIntoView: true
                )
                self.window?.makeKeyAndOrderFront(nil)
            }
        case .sunburst:
            goHome(nil)
            if viewMode != .disk {
                toggleDiskSpace(nil)
            }
        case .path:
            seedScreenshotHistory(through: [
                ScreenshotDemo.pathFolder(in: homeURL)
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.beginPathEditing(nil)
                self.breadcrumb.setEditingText("~/Pictures/Tri")
                Task { await self.breadcrumb.completeEditingTab() }
                self.window?.makeKeyAndOrderFront(nil)
            }
        case .copy:
            seedScreenshotHistory(through: [
                ScreenshotDemo.copyFolder(in: homeURL)
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                let total = ScreenshotDemo.copyFileSize()
                self.fileList.showFileOperationProgress(
                    FileOperationProgress(
                        verb: "Copying",
                        currentName: ScreenshotDemo.copyFileName(),
                        completedBytes: Int64(Double(total) * 0.6),
                        totalBytes: total,
                        completedItems: 0,
                        totalItems: 1
                    )
                )
                self.window?.makeKeyAndOrderFront(nil)
            }
        case .settings:
            seedScreenshotHistory(through: [
                homeURL.appendingPathComponent("Documents", isDirectory: true),
                ScreenshotDemo.listFolder(in: homeURL)
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                self.fileList.restore(
                    selected: [ScreenshotDemo.listSelection(in: self.homeURL)],
                    scroll: 0,
                    scrollSelectionIntoView: true
                )
            }
        case .onboarding:
            break
        }
    }

    func applyScreenshotContentSize(_ size: NSSize) {
        guard let window else { return }
        window.setContentSize(size)
        pinSidebarIfNeeded()
        window.makeKeyAndOrderFront(nil)
    }

    private func seedScreenshotHistory(through urls: [URL]) {
        for url in urls {
            openFolder(url)
        }
    }
    #endif

    /// Conflict alerts must run on the main thread. The transfer itself stays
    /// on the volume queue and waits here for Keep Both, Replace, or Stop.
    private static func conflictAnswer(name: String, applyToAllEnabled: Bool) -> (KeepBothReplaceStop, Bool) {
        if Thread.isMainThread {
            return FileOperationAlert.conflict(name: name, applyToAllEnabled: applyToAllEnabled)
        }
        var answer: (KeepBothReplaceStop, Bool) = (.stop, false)
        DispatchQueue.main.sync {
            answer = FileOperationAlert.conflict(name: name, applyToAllEnabled: applyToAllEnabled)
        }
        return answer
    }
}
