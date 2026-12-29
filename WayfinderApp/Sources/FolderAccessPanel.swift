import AppKit
import WayfinderCore

/// Shared Open-panel grant used by the Home onboarding step and Settings.
enum FolderAccessPanel {
    static func present(
        from window: NSWindow?,
        directory: URL,
        message: String,
        completion: @escaping (URL?) -> Void
    ) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.prompt = "Grant Access"
        openPanel.message = message
        openPanel.directoryURL = directory
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            let picked = response == .OK ? openPanel.url : nil
            DispatchQueue.main.async {
                completion(picked)
            }
        }
        if let window {
            openPanel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(openPanel.runModal())
        }
    }

    static func homeMessage() -> String {
        "Choose your Home folder. Wayfinder will remember access to it, including Desktop, Documents, and Downloads."
    }

    static func folderMessage() -> String {
        "Wayfinder will remember access to this folder."
    }
}
