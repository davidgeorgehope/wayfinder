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

final class MainWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?

    private let fileAccess: FileAccess
    private let homeURL: URL
    private let settings: ViewSettingsStore
    private let history: NavigationHistory
    private let pathResolver: PathResolver
    private let toolbarController = NavigationToolbarController()
    private let sidebar = SidebarViewController()
    private let fileList = FileListViewController()
    private let sunburst = SunburstViewController()
    private lazy var browser = BrowserContainerViewController(fileList: fileList, sunburst: sunburst)
    private let diskScanner = DiskUsageScanner()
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
    private var monitors: [Any] = []
    private var scheduledFrameLock = false
    private var didInstallAutosave = false
    /// Captured before autosave is installed, so a collapse during setup cannot
    /// be written out and then read back as the user's frame.
    private let frameToRestore: NSRect?
    private let shouldPinSidebar: Bool

    private static let frameAutosaveName = "wayfinder.main.v2"
    private static let splitAutosaveName = "wayfinder.split.v2"

    init(fileAccess: FileAccess, homeURL: URL, settings: ViewSettingsStore) {
        let canonicalHome = homeURL.canonicalForNavigation
        self.fileAccess = fileAccess
        self.homeURL = canonicalHome
        self.settings = settings
        history = NavigationHistory(current: NavigationSnapshot(url: canonicalHome))
        pathResolver = PathResolver(homeDirectory: canonicalHome)
        frameToRestore = Self.runningUITest ? nil : Self.savedFrame()
        shouldPinSidebar = Self.runningUITest || !Self.hasSavedSplit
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
            selector: #selector(volumesChanged),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(volumesChanged),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(viewSettingsChanged),
            name: .wayfinderViewSettingsChanged,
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
            NSWorkspace.shared.open(item.url)
        }
    }

    @objc func beginPathEditing(_ sender: Any?) {
        breadcrumb.beginEditing(path: pathResolver.editablePath(for: history.current.url))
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
        default:
            return true
        }
    }

    func windowWillClose(_ notification: Notification) {
        cancelDiskScan()
        watcher.stop()
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        onClose?()
    }

    override func showWindow(_ sender: Any?) {
        ensureDefaultFrame()
        super.showWindow(sender)
        ensureDefaultFrame()
    }

    private static var runningUITest: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--ui-testing") || arguments.contains("--fresh-access")
    }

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
        guard !didInstallAutosave, !Self.runningUITest, let window else { return }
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
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame
        if let visible {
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

        if let wayfinderWindow = window as? WayfinderWindow {
            wayfinderWindow.onSideBack = { [weak self] in self?.goBack(nil) }
            wayfinderWindow.onSideForward = { [weak self] in self?.goForward(nil) }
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
        sunburst.onQuickLook = { [weak self] url in self?.quickLook(url) }
        sunburst.onTrash = { [weak self] url in self?.moveToTrash(url) }
        sunburst.onCancel = { [weak self] in self?.cancelDiskScan() }
        sunburst.onRescan = { [weak self] in self?.reload(nil) }
        sunburst.onGrant = { [weak self] in self?.requestGrant() }

        sidebar.onSelect = { [weak self] url in
            self?.openFolder(url)
        }
        fileList.onOpen = { [weak self] item in
            guard let self else { return }
            if item.sortsAsFolder {
                self.openFolder(item.url)
            } else {
                NSWorkspace.shared.open(item.url)
            }
        }
        fileList.onSortChange = { [weak self] key, ascending in
            guard let self else { return }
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

        breadcrumb.onSelect = { [weak self] url in
            self?.openFolder(url)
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
            return (try? self.fileAccess.childFolderNames(in: url)) ?? []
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

        if chars == "l", flags == .command || flags == .control {
            beginPathEditing(nil)
            return nil
        }
        if chars == "[", flags == .command {
            goBack(nil)
            return nil
        }
        if chars == "]", flags == .command {
            goForward(nil)
            return nil
        }
        if event.specialKey == .upArrow, flags == .command {
            goUp(nil)
            return nil
        }
        // Escape is key code 53. NSEvent.SpecialKey has no escape case.
        if breadcrumb.isEditing, event.keyCode == 53 {
            breadcrumb.cancelEditing()
            return nil
        }
        if editing {
            return event
        }
        if let key = event.specialKey, flags == .option {
            if key == .leftArrow {
                goBack(nil)
                return nil
            }
            if key == .rightArrow {
                goForward(nil)
                return nil
            }
            if key == .upArrow {
                goUp(nil)
                return nil
            }
            if key == .downArrow {
                openSelected(nil)
                return nil
            }
        }
        if chars == "h", flags == [.command, .shift] {
            goHome(nil)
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
        if raw == " ", flags.isEmpty, viewMode == .disk {
            if let url = sunburst.quickLookTarget() {
                quickLook(url)
            }
            return nil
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
        history.navigate(to: NavigationSnapshot(url: canonical))
        loadCurrent(restore: history.current)
    }

    private func reloadCurrent() {
        capturePresentation()
        loadCurrent(restore: history.current)
    }

    private func loadCurrent(restore: NavigationSnapshot?) {
        let url = history.current.url
        loadToken += 1
        let token = loadToken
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
            fileList.showGrant(title: title, message: message)
            sunburst.showGrant(title: title, message: message)
            return
        }

        window?.representedURL = url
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
                result = .success(try await access.contents(of: url, includingHidden: true))
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.loadToken else { return }
                switch result {
                case .success(let items):
                    self.allItems = items
                    self.applySort(restore: restore)
                    self.fileList.focusList()
                case .failure(let error):
                    self.watcher.stop()
                    self.present(error, for: url)
                }
            }
        }
    }

    private func applySort(restore: NavigationSnapshot?) {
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
        refreshChrome()
    }

    private func present(_ error: Error, for url: URL) {
        if let accessError = error as? FileAccessError, case .needsGrant = accessError {
            window?.representedURL = nil
            fileList.showGrant(title: grantTitle(for: url), message: grantMessage(for: url))
            return
        }
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        fileList.showFailure(message)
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
        let realHomeURL = homeURL
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.prompt = "Grant Access"
        openPanel.message = "Wayfinder will remember access to this folder."
        if pending.representsSameLocation(as: realHomeURL) {
            openPanel.directoryURL = realHomeURL
        } else {
            openPanel.directoryURL = pending
        }
        guard let window else { return }
        openPanel.beginSheetModal(for: window) { [weak self] response in
            let picked = openPanel.url
            DispatchQueue.main.async {
                guard let self, response == .OK, let picked else { return }
                do {
                    try self.fileAccess.grant(picked)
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
    }

    private func submitPath(_ text: String) {
        let url = pathResolver.resolve(text, relativeTo: history.current.url)
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if exists, !isDirectory.boolValue {
            breadcrumb.show(
                segments: pathResolver.breadcrumbSegments(for: history.current.url),
                currentURL: history.current.url,
                resolver: pathResolver
            )
            NSWorkspace.shared.open(url)
            fileList.focusList()
            return
        }
        openFolder(url)
    }

    private func capturePresentation() {
        let presentation = fileList.presentation()
        history.updatePresentation(selectedItemURLs: presentation.selected, scrollOffset: presentation.scroll)
    }

    private func refreshSidebar() {
        sidebar.setPlaces(places, volumes: volumeList())
        sidebar.select(url: history.current.url)
    }

    private var places: [SidebarPlace] {
        [
            SidebarPlace(title: "Home", symbol: "house.fill", url: homeURL, accessibilityIdentifier: "sidebar.Home"),
            SidebarPlace(title: "Desktop", symbol: "desktopcomputer", url: homeURL.appendingPathComponent("Desktop"), accessibilityIdentifier: "sidebar.Desktop"),
            SidebarPlace(title: "Documents", symbol: "folder.fill", url: homeURL.appendingPathComponent("Documents"), accessibilityIdentifier: "sidebar.Documents"),
            SidebarPlace(title: "Downloads", symbol: "arrow.down.circle", url: homeURL.appendingPathComponent("Downloads"), accessibilityIdentifier: "sidebar.Downloads"),
            SidebarPlace(title: "Applications", symbol: "square.grid.2x2", url: URL(fileURLWithPath: "/Applications"), accessibilityIdentifier: "sidebar.Applications")
        ]
    }

    private func volumeList() -> [(name: String, url: URL)] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeNameKey],
            options: [.skipHiddenVolumes]
        ) ?? []
        return urls.compactMap { url in
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? url.lastPathComponent
            guard !name.isEmpty else { return nil }
            return (name, url)
        }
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
                sunburst.showGrant(title: grantTitle(for: history.current.url), message: grantMessage(for: history.current.url))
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
            sunburst.showGrant(title: grantTitle(for: url), message: grantMessage(for: url))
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
        if parent.representsSameLocation(as: history.current.url) {
            history.current.selectedItemURLs = [url]
            history.current.scrollsSelectionIntoView = true
            loadCurrent(restore: history.current)
        } else {
            history.navigate(to: NavigationSnapshot(
                url: parent,
                selectedItemURLs: [url],
                scrollOffset: 0,
                scrollsSelectionIntoView: true
            ))
            loadCurrent(restore: history.current)
        }
    }

    private func quickLook(_ url: URL) {
        sunburst.prepareQuickLook(url)
        window?.makeFirstResponder(sunburst.canvasView)
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func moveToTrash(_ url: URL) {
        let original = url
        let removingCurrent = original.representsSameLocation(as: history.current.url)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: original, resultingItemURL: &resulting)
            } catch {
                DispatchQueue.main.async {
                    self?.sunburst.showStatus(error.localizedDescription)
                }
                return
            }
            let trashed = resulting as URL?
            DispatchQueue.main.async {
                guard let self else { return }
                self.window?.undoManager?.registerUndo(withTarget: self) { target in
                    target.restoreTrashedItem(trashed, to: original)
                }
                self.window?.undoManager?.setActionName("Move to Trash")
                self.diskScanner.invalidate(original.deletingLastPathComponent())
                if removingCurrent {
                    self.forceDiskScan = true
                    self.diskTransition = .ascend
                    self.goUp(nil)
                } else if self.viewMode == .disk {
                    self.forceDiskScan = true
                    self.diskTransition = .rescan
                    self.loadCurrent(restore: self.history.current)
                }
            }
        }
    }

    private func restoreTrashedItem(_ trashed: URL?, to original: URL) {
        guard let trashed else { return }
        do {
            try FileManager.default.createDirectory(
                at: original.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.moveItem(at: trashed, to: original)
        } catch {
            sunburst.showStatus("Couldn't put the item back.")
            return
        }
        window?.undoManager?.registerUndo(withTarget: self) { target in
            target.moveToTrash(original)
        }
        window?.undoManager?.setActionName("Move to Trash")
        diskScanner.invalidate(original.deletingLastPathComponent())
        guard viewMode == .disk else { return }
        forceDiskScan = true
        diskTransition = .rescan
        loadCurrent(restore: history.current)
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

    @objc private func volumesChanged() {
        refreshSidebar()
    }

    @objc private func viewSettingsChanged() {
        refreshChrome()
        guard fileAccess.accessStatus(for: history.current.url) == .granted else { return }
        capturePresentation()
        applySort(restore: history.current)
    }
}
