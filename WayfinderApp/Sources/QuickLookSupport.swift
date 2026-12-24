import AppKit
import Quartz

final class PreviewFile: NSObject, QLPreviewItem {
    let url: URL
    init(url: URL) { self.url = url }
    var previewItemURL: URL? { url }
    var previewItemTitle: String? { url.lastPathComponent }
}

/// Shared Quick Look panel used by the file list and the sunburst.
final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private(set) var urls: [URL] = []

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && (QLPreviewPanel.shared()?.isVisible ?? false)
    }

    /// `NSResponder` has no `window` on the Xcode 27 SDK. The caller passes the
    /// window so this compiles on both that SDK and the macos-15 CI image.
    func show(_ urls: [URL], focusing responder: NSResponder?, in window: NSWindow?) {
        self.urls = urls
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        if let responder {
            window?.makeFirstResponder(responder)
        }
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func updateIfVisible(_ urls: [URL]) {
        guard isVisible else { return }
        self.urls = urls
        QLPreviewPanel.shared()?.reloadData()
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard urls.indices.contains(index) else { return nil }
        return PreviewFile(url: urls[index])
    }
}
