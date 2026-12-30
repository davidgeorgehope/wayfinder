import AppKit
import UniformTypeIdentifiers

enum FileOpening {
    /// Opens a file with its default app. Starts security-scoped access when the
    /// URL came from a drop or a bookmark so Launch Services can read it.
    @discardableResult
    static func open(_ url: URL) -> Bool {
        withAccess(url) {
            NSWorkspace.shared.open(url)
        }
    }

    static func applications(toOpen url: URL) -> [URL] {
        withAccess(url) {
            NSWorkspace.shared.urlsForApplications(toOpen: url)
        }
    }

    @discardableResult
    static func open(_ url: URL, withApplicationAt application: URL) -> Bool {
        withAccess(url) {
            NSWorkspace.shared.open(
                [url],
                withApplicationAt: application,
                configuration: NSWorkspace.OpenConfiguration(),
                completionHandler: nil
            )
            return true
        }
    }

    static func chooseApplication() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        panel.message = "Choose an application to open the selection."
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func revealInFinder(_ urls: [URL]) {
        for url in urls {
            _ = url.startAccessingSecurityScopedResource()
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func copyPaths(_ urls: [URL]) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
    }

    @discardableResult
    static func withAccess<T>(_ url: URL, _ body: () -> T) -> T {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return body()
    }

    static func startAccessing(_ urls: [URL]) -> [URL] {
        urls.filter { $0.startAccessingSecurityScopedResource() }
    }

    static func stopAccessing(_ urls: [URL]) {
        for url in urls {
            url.stopAccessingSecurityScopedResource()
        }
    }
}

enum FileOperationAlert {
    static func message(_ text: String, informative: String? = nil) {
        let alert = NSAlert()
        alert.messageText = text
        if let informative {
            alert.informativeText = informative
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    static func conflict(name: String, applyToAllEnabled: Bool) -> (KeepBothReplaceStop, Bool) {
        let alert = NSAlert()
        alert.messageText = "An item named “\(name)” already exists in this location."
        alert.informativeText = "Replace moves the existing item to the Trash, then copies or moves the new item into place. If that transfer is cancelled or fails, the original item is put back. Keep Both leaves the existing item where it is."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Stop")
        if applyToAllEnabled {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Apply to All"
        }
        let response = alert.runModal()
        let apply = alert.suppressionButton?.state == .on
        switch response {
        case .alertFirstButtonReturn:
            return (.keepBoth, apply)
        case .alertSecondButtonReturn:
            return (.replace, apply)
        default:
            return (.stop, apply)
        }
    }
}

enum KeepBothReplaceStop {
    case keepBoth
    case replace
    case stop
}
