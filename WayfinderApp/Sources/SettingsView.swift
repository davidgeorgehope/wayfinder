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

struct SettingsView: View {
    @StateObject private var model: SettingsModel

    init(store: ViewSettingsStore) {
        _model = StateObject(wrappedValue: SettingsModel(store: store))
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
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 460)
        .onAppear { model.reload() }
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
