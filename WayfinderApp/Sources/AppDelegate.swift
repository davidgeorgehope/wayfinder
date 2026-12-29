import AppKit
import SwiftUI
import WayfinderCore

@main
enum WayfinderMain {
    static func main() {
        LaunchTimer.markProcessMain()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var fileAccess: FileAccess?
    private var fileOperations: FileOperating = FileOperations()
    /// Real `/Users/<name>` home. `NSHomeDirectory()` is the sandbox container.
    private var homeURL = RealHomeDirectory.resolve()
    private var settings = ViewSettingsStore(store: UserDefaultsKeyValueStore())
    private var shortcuts = NavigationShortcutStore(store: UserDefaultsKeyValueStore())
    private var windows: [MainWindowController] = []
    private var settingsWindow: NSWindow?
    /// Shared so Cut in one window can Paste in another.
    private let fileClipboard = FileClipboard()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        guard !shouldSkipInterface else { return }
        configureServices()
        #if DEBUG
        FileOperationThreadGuard.isEnforcingOffMainThread = true
        #endif
        MainMenu.install()
        MainMenu.apply(shortcuts)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(navigationShortcutsChanged),
            name: .wayfinderNavigationShortcutsChanged,
            object: nil
        )
    }

    @objc private func navigationShortcutsChanged() {
        MainMenu.apply(shortcuts)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !shouldSkipInterface else { return }
        openNewWindow(awaitingAccessRestore: true)
        NSApp.activate()
        LaunchTimer.markWindowVisible()
        guard let fileAccess else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            _ = fileAccess.restorePersistedAccess()
            DispatchQueue.main.async {
                self?.windows.forEach { $0.reloadAfterAccessRestore() }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, fileAccess != nil {
            openNewWindow(awaitingAccessRestore: false)
        }
        return true
    }

    @objc func newWindow(_ sender: Any?) {
        openNewWindow(awaitingAccessRestore: false)
    }

    @objc func showSettings(_ sender: Any?) {
        if settingsWindow == nil {
            guard let fileAccess else { return }
            let host = NSHostingController(
                rootView: SettingsView(
                    store: settings,
                    shortcuts: shortcuts,
                    fileAccess: fileAccess,
                    homeURL: homeURL
                )
            )
            let window = NSWindow(contentViewController: host)
            window.title = "Settings"
            window.styleMask = [.titled, .closable]
            window.setContentSize(NSSize(width: 500, height: 720))
            window.setAccessibilityIdentifier("settings.window")
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        settingsWindow?.center()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc func showNavigationHelp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Moving around"
        alert.informativeText = """
        Back and Forward: ⌥← and ⌥→, or ⌘[ and ⌘]. Side mouse buttons do the same.
        Up to the enclosing folder: ⌥↑ or ⌘↑.
        Settings ▸ Navigation shortcuts can rebind those keys.
        Open the selection: Return or ⌥↓. Settings can set Return to rename instead.
        Rename: F2, Edit ▸ Rename, or the context menu. New Folder: ⌘⇧N. Duplicate: ⌘D. Move to Trash: ⌘⌫.
        Cut files: ⌘X (items dim until you paste). Copy: ⌘C. Paste: ⌘V moves a cut and copies a copy. ⌘⌥V always moves. Escape cancels a pending cut.
        Home: the Home button, or ⌘⇧H.
        Edit the path: ⌘L or ⌃L. Tab completes folder names. Escape cancels.
        Show hidden files: ⌘⇧.
        Disk space: ⌘⇧D. Rescan with ⌘R or F5. Click a folder wedge to open it; click the center to go up.
        """
        alert.runModal()
    }

    private var shouldSkipInterface: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ui-testing") || arguments.contains("--fresh-access") {
            return false
        }
        return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private func configureServices() {
        let arguments = ProcessInfo.processInfo.arguments
        #if DEBUG
        if arguments.contains("--ui-testing") {
            homeURL = (try? DemoFixture.makeHome()) ?? FileManager.default.temporaryDirectory
            fileAccess = DirectFileAccess(
                listing: ResponsiveDirectoryListing(reader: UITestDirectoryReader())
            )
            fileOperations = UITestFileOperations.make(arguments: arguments)
            let isolated = isolatedDefaults(reset: !arguments.contains("--keep-view-settings"))
            settings = ViewSettingsStore(store: UserDefaultsKeyValueStore(defaults: isolated))
            shortcuts = NavigationShortcutStore(store: UserDefaultsKeyValueStore(defaults: isolated))
            return
        }
        if arguments.contains("--fresh-access") {
            homeURL = RealHomeDirectory.resolve()
            fileAccess = SandboxedFileAccess(
                persistence: InMemoryBookmarkPersistence(),
                coder: SecurityScopedBookmarkCoder(),
                alwaysAllowedRoots: []
            )
            let isolated = isolatedDefaults(reset: true)
            settings = ViewSettingsStore(store: UserDefaultsKeyValueStore(defaults: isolated))
            shortcuts = NavigationShortcutStore(store: UserDefaultsKeyValueStore(defaults: isolated))
            return
        }
        #endif
        homeURL = RealHomeDirectory.resolve()
        fileAccess = SandboxedFileAccess(
            persistence: makeBookmarkPersistence(),
            coder: SecurityScopedBookmarkCoder(),
            alwaysAllowedRoots: sandboxContainerRoots()
        )
        settings = ViewSettingsStore(store: UserDefaultsKeyValueStore())
        shortcuts = NavigationShortcutStore(store: UserDefaultsKeyValueStore())
    }

    private func openNewWindow(awaitingAccessRestore: Bool) {
        guard let fileAccess else { return }
        let controller = MainWindowController(
            fileAccess: fileAccess,
            homeURL: homeURL,
            settings: settings,
            shortcuts: shortcuts,
            clipboard: fileClipboard,
            fileOperations: fileOperations
        )
        controller.onClose = { [weak self, weak controller] in
            self?.windows.removeAll { $0 === controller }
        }
        windows.append(controller)
        controller.showWindow(nil)
        controller.start(awaitingAccessRestore: awaitingAccessRestore)
    }

    private func isolatedDefaults(reset: Bool) -> UserDefaults {
        let name = "wayfinder.uitest"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        if reset {
            defaults.removePersistentDomain(forName: name)
        }
        return defaults
    }

    private func makeBookmarkPersistence() -> BookmarkPersistence {
        if let url = try? FileBookmarkPersistence.defaultFileURL() {
            return FileBookmarkPersistence(fileURL: url)
        }
        return InMemoryBookmarkPersistence()
    }

    /// The sandbox container is readable without a user bookmark. Outside the sandbox
    /// this returns nothing, so Home still goes through Grant Folder Access.
    private func sandboxContainerRoots() -> [URL] {
        guard ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil,
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return []
        }
        return [support.deletingLastPathComponent().deletingLastPathComponent()]
    }
}
