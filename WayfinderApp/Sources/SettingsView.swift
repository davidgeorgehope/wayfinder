import AppKit
import Combine
import SwiftUI
import WayfinderCore

final class SettingsModel: ObservableObject {
    @Published var showHiddenFiles: Bool
    @Published var foldersOnTop: Bool
    @Published var returnKeyBehavior: ReturnKeyBehavior
    @Published var shortcutLabels: [NavigationAction: String]
    @Published var recordingAction: NavigationAction?
    private let store: ViewSettingsStore
    private let shortcuts: NavigationShortcutStore
    private var observer: NSObjectProtocol?
    private var shortcutObserver: NSObjectProtocol?
    private var recordMonitor: Any?

    init(store: ViewSettingsStore, shortcuts: NavigationShortcutStore) {
        self.store = store
        self.shortcuts = shortcuts
        showHiddenFiles = store.showHiddenFiles
        foldersOnTop = store.defaults.foldersOnTop
        returnKeyBehavior = store.returnKeyBehavior
        shortcutLabels = Self.labels(from: shortcuts)
        observer = NotificationCenter.default.addObserver(
            forName: .wayfinderViewSettingsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
        shortcutObserver = NotificationCenter.default.addObserver(
            forName: .wayfinderNavigationShortcutsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reloadShortcuts()
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        if let shortcutObserver {
            NotificationCenter.default.removeObserver(shortcutObserver)
        }
        stopRecording()
    }

    func reload() {
        showHiddenFiles = store.showHiddenFiles
        foldersOnTop = store.defaults.foldersOnTop
        returnKeyBehavior = store.returnKeyBehavior
        reloadShortcuts()
    }

    func apply() {
        store.showHiddenFiles = showHiddenFiles
        store.returnKeyBehavior = returnKeyBehavior
        var preferences = store.defaults
        preferences.foldersOnTop = foldersOnTop
        store.setDefault(preferences)
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: store)
    }

    func reset() {
        store.resetAllOverrides()
        reload()
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: store)
    }

    func beginRecording(_ action: NavigationAction) {
        stopRecording()
        recordingAction = action
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                self.stopRecording()
                return nil
            }
            guard let chord = KeyChord(event: event), chord.hasModifier else {
                return nil
            }
            self.shortcuts.rebind(action, to: chord)
            NotificationCenter.default.post(name: .wayfinderNavigationShortcutsChanged, object: self.shortcuts)
            self.stopRecording()
            return nil
        }
    }

    func resetShortcuts() {
        stopRecording()
        shortcuts.reset()
        NotificationCenter.default.post(name: .wayfinderNavigationShortcutsChanged, object: shortcuts)
    }

    func stopRecording() {
        if let recordMonitor {
            NSEvent.removeMonitor(recordMonitor)
            self.recordMonitor = nil
        }
        recordingAction = nil
    }

    private func reloadShortcuts() {
        shortcutLabels = Self.labels(from: shortcuts)
    }

    private static func labels(from shortcuts: NavigationShortcutStore) -> [NavigationAction: String] {
        var labels: [NavigationAction: String] = [:]
        for action in NavigationAction.allCases {
            labels[action] = shortcuts.displayName(for: action)
        }
        return labels
    }
}

final class FolderAccessSettingsModel: ObservableObject {
    @Published var locations: [URL] = []
    private let fileAccess: FileAccess
    private let homeURL: URL
    private var observer: NSObjectProtocol?

    init(fileAccess: FileAccess, homeURL: URL) {
        self.fileAccess = fileAccess
        self.homeURL = homeURL
        reload()
        observer = NotificationCenter.default.addObserver(
            forName: .wayfinderFolderAccessChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reload()
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func reload() {
        locations = fileAccess.grantedLocations()
    }

    func revoke(_ url: URL) {
        fileAccess.revoke(url)
        reload()
        NotificationCenter.default.post(name: .wayfinderFolderAccessChanged, object: fileAccess)
    }

    func grantAnotherFolder() {
        let directory = HomeFolderOnboarding.needsHomeGrant(access: fileAccess, home: homeURL)
            ? HomeFolderOnboarding.openPanelDirectory(forHome: homeURL)
            : homeURL
        let window = NSApp.windows.first { $0.title == "Settings" } ?? NSApp.keyWindow
        FolderAccessPanel.present(
            from: window,
            directory: directory,
            message: FolderAccessPanel.folderMessage()
        ) { [weak self] picked in
            guard let self, let picked else { return }
            do {
                try self.fileAccess.grant(picked)
                self.reload()
                NotificationCenter.default.post(name: .wayfinderFolderAccessChanged, object: self.fileAccess)
            } catch {
                FileOperationAlert.message("Couldn't save folder access.", informative: error.localizedDescription)
            }
        }
    }

    func displayName(for url: URL) -> String {
        if url.representsSameLocation(as: homeURL) {
            return "Home — \(url.path)"
        }
        return url.path
    }
}

struct SettingsView: View {
    @StateObject private var model: SettingsModel
    @StateObject private var accessModel: FolderAccessSettingsModel

    init(store: ViewSettingsStore, shortcuts: NavigationShortcutStore, fileAccess: FileAccess, homeURL: URL) {
        _model = StateObject(wrappedValue: SettingsModel(store: store, shortcuts: shortcuts))
        _accessModel = StateObject(wrappedValue: FolderAccessSettingsModel(fileAccess: fileAccess, homeURL: homeURL))
    }

    var body: some View {
        Form {
            Toggle("Show hidden files", isOn: hiddenBinding)
                .accessibilityIdentifier("settings.showHiddenFiles")
            Toggle("Folders on top", isOn: foldersBinding)
                .accessibilityIdentifier("settings.foldersOnTop")
            Picker("Return key", selection: returnKeyBinding) {
                Text("Open").tag(ReturnKeyBehavior.open)
                Text("Rename").tag(ReturnKeyBehavior.rename)
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier("settings.returnKey")
            Text("Open is the default: Return opens files and enters folders. Rename starts an inline edit, matching Finder. F2 always renames. On a keyboard without an easy F-row, use Edit ▸ Rename or the context menu.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Folders stay above files unless a folder keeps its own view. Those choices are stored in Wayfinder, never in .DS_Store files.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reset all folder views") {
                model.reset()
            }
            .accessibilityIdentifier("settings.resetFolderViews")

            Section("Navigation shortcuts") {
                ForEach(NavigationAction.allCases, id: \.self) { action in
                    HStack {
                        Text(action.title)
                        Spacer()
                        Text(model.recordingAction == action ? "Press shortcut…" : (model.shortcutLabels[action] ?? ""))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings.shortcut.\(action.rawValue)")
                        Button(model.recordingAction == action ? "Cancel" : "Rebind") {
                            if model.recordingAction == action {
                                model.stopRecording()
                            } else {
                                model.beginRecording(action)
                            }
                        }
                        .accessibilityIdentifier("settings.shortcut.\(action.rawValue).rebind")
                    }
                }
                Button("Reset navigation shortcuts") {
                    model.resetShortcuts()
                }
                .accessibilityIdentifier("settings.shortcut.reset")
                Text("Click Rebind, then press the new keys. Escape cancels. Shortcuts stay on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("settings.shortcuts")

            Section {
                if accessModel.locations.isEmpty {
                    Text("No folders granted yet. Grant Home to open Desktop, Documents, and Downloads.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings.folderAccess.empty")
                } else {
                    ForEach(accessModel.locations, id: \.path) { url in
                        HStack(alignment: .firstTextBaseline) {
                            Text(accessModel.displayName(for: url))
                                .lineLimit(2)
                                .accessibilityIdentifier("settings.folderAccess.location")
                            Spacer()
                            Button("Revoke") {
                                accessModel.revoke(url)
                            }
                            .accessibilityIdentifier("settings.folderAccess.revoke")
                        }
                    }
                }
                Button("Grant Another Folder…") {
                    accessModel.grantAnotherFolder()
                }
                .accessibilityIdentifier("settings.folderAccess.grantAnother")
            } header: {
                Text("Folder Access")
                    .accessibilityIdentifier("settings.folderAccess")
            } footer: {
                Text("Wayfinder can only open folders you grant. Revoking a folder takes effect immediately.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 460, height: 680)
        .onAppear {
            model.reload()
            accessModel.reload()
        }
        .onDisappear { model.stopRecording() }
        .accessibilityIdentifier("settings.form")
    }

    private var hiddenBinding: Binding<Bool> {
        Binding(
            get: { model.showHiddenFiles },
            set: { model.showHiddenFiles = $0; model.apply() }
        )
    }

    private var foldersBinding: Binding<Bool> {
        Binding(
            get: { model.foldersOnTop },
            set: { model.foldersOnTop = $0; model.apply() }
        )
    }

    private var returnKeyBinding: Binding<ReturnKeyBehavior> {
        Binding(
            get: { model.returnKeyBehavior },
            set: { model.returnKeyBehavior = $0; model.apply() }
        )
    }
}
