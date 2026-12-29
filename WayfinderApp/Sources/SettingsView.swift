import AppKit
import Combine
import SwiftUI
import WayfinderCore

final class SettingsModel: ObservableObject {
    @Published var showHiddenFiles: Bool
    @Published var foldersOnTop: Bool
    @Published var returnKeyBehavior: ReturnKeyBehavior
    private let store: ViewSettingsStore
    private var observer: NSObjectProtocol?

    init(store: ViewSettingsStore) {
        self.store = store
        showHiddenFiles = store.showHiddenFiles
        foldersOnTop = store.defaults.foldersOnTop
        returnKeyBehavior = store.returnKeyBehavior
        observer = NotificationCenter.default.addObserver(
            forName: .wayfinderViewSettingsChanged,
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
        showHiddenFiles = store.showHiddenFiles
        foldersOnTop = store.defaults.foldersOnTop
        returnKeyBehavior = store.returnKeyBehavior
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

    init(store: ViewSettingsStore, fileAccess: FileAccess, homeURL: URL) {
        _model = StateObject(wrappedValue: SettingsModel(store: store))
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
        .frame(width: 460, height: 560)
        .onAppear {
            model.reload()
            accessModel.reload()
        }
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
