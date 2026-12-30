import AppKit
import Combine
import SwiftUI
import WayfinderCore

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case shortcuts
    case folderAccess

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .shortcuts: return "Shortcuts"
        case .folderAccess: return "Folder Access"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .shortcuts: return "keyboard"
        case .folderAccess: return "folder"
        }
    }
}

final class SettingsPaneStore: ObservableObject {
    @Published var pane: SettingsPane

    init(pane: SettingsPane = .general) {
        self.pane = pane
    }
}

final class SettingsModel: ObservableObject {
    @Published var showHiddenFiles: Bool
    @Published var foldersOnTop: Bool
    @Published var returnKeyBehavior: ReturnKeyBehavior
    @Published var shortcutLabels: [NavigationAction: String]
    @Published var recordingAction: NavigationAction?
    @Published var resetMessage: String?
    @Published var shortcutMessage: String?
    @Published var conflictAction: NavigationAction?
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

    func confirmResetFolderViews() {
        let alert = NSAlert()
        alert.messageText = "Reset all folder views?"
        alert.informativeText = "Every folder will use the default sort, and hidden files will be hidden again."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        reset()
    }

    func reset() {
        store.resetAllOverrides()
        reload()
        resetMessage = "Folder views were reset."
        NotificationCenter.default.post(name: .wayfinderViewSettingsChanged, object: store)
    }

    func beginRecording(_ action: NavigationAction) {
        stopRecording()
        shortcutMessage = nil
        conflictAction = nil
        recordingAction = action
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                self.stopRecording()
                return nil
            }
            guard let chord = KeyChord(event: event), chord.isBindable else {
                return nil
            }
            if let owner = self.shortcuts.conflict(rebinding: action, to: chord) {
                self.shortcutMessage = "\(chord.displayName) is already used by \(owner.title)."
                self.conflictAction = action
                self.stopRecording()
                return nil
            }
            self.shortcuts.rebind(action, to: chord, stealConflicts: false)
            NotificationCenter.default.post(name: .wayfinderNavigationShortcutsChanged, object: self.shortcuts)
            self.stopRecording()
            return nil
        }
    }

    func resetShortcuts() {
        stopRecording()
        shortcutMessage = nil
        conflictAction = nil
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
        #if DEBUG
        if ScreenshotDemo.isActive, locations.isEmpty {
            locations = ScreenshotDemo.demoGrantedLocations
        }
        #endif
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
        #if DEBUG
        let path = ScreenshotDemo.displayPath(for: url)
        #else
        let path = url.path
        #endif
        if url.representsSameLocation(as: homeURL) || path == "/Users/alex" {
            return "Home — \(path)"
        }
        return path
    }
}

struct SettingsView: View {
    @StateObject private var model: SettingsModel
    @StateObject private var accessModel: FolderAccessSettingsModel
    @ObservedObject private var panes: SettingsPaneStore

    init(
        store: ViewSettingsStore,
        shortcuts: NavigationShortcutStore,
        fileAccess: FileAccess,
        homeURL: URL,
        panes: SettingsPaneStore
    ) {
        _model = StateObject(wrappedValue: SettingsModel(store: store, shortcuts: shortcuts))
        _accessModel = StateObject(wrappedValue: FolderAccessSettingsModel(fileAccess: fileAccess, homeURL: homeURL))
        self.panes = panes
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer(minLength: 0)
                Picker("Settings pane", selection: $panes.pane) {
                    ForEach(SettingsPane.allCases) { pane in
                        Text(pane.title)
                            .tag(pane)
                            .accessibilityIdentifier("settings.pane.\(pane.rawValue)")
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Settings pane")
                .frame(width: 340)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .accessibilityIdentifier("settings.panes")

            Group {
                switch panes.pane {
                case .general:
                    generalPane
                case .shortcuts:
                    shortcutsPane
                case .folderAccess:
                    folderAccessPane
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 520, height: 600)
        .onAppear {
            model.reload()
            accessModel.reload()
        }
        .onDisappear { model.stopRecording() }
        .accessibilityIdentifier("settings.form")
    }

    private var generalPane: some View {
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
            Text("Return opens files and folders. Rename starts an inline edit. F2 always starts rename unless you change it in Shortcuts.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reset all folder views") {
                model.confirmResetFolderViews()
            }
            .accessibilityIdentifier("settings.resetFolderViews")
            if let resetMessage = model.resetMessage {
                Text(resetMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings.resetFolderViews.feedback")
            }
        }
        .formStyle(.grouped)
        .padding(.horizontal, 8)
    }

    private var shortcutsPane: some View {
        Form {
            ForEach(NavigationAction.allCases, id: \.self) { action in
                VStack(alignment: .leading, spacing: 4) {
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
                    if model.conflictAction == action, let shortcutMessage = model.shortcutMessage {
                        Text(shortcutMessage)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("settings.shortcut.conflict")
                    }
                }
            }
            Button("Reset Shortcuts") {
                model.resetShortcuts()
            }
            .accessibilityIdentifier("settings.shortcut.reset")
            Text("Click Rebind, then press the new keys. Escape cancels.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
        .padding(.horizontal, 8)
        .accessibilityIdentifier("settings.shortcuts")
    }

    private var folderAccessPane: some View {
        Form {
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
            Text("Wayfinder can only open folders you grant. Revoking a folder takes effect immediately.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
        .padding(.horizontal, 8)
        .accessibilityIdentifier("settings.folderAccess")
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
