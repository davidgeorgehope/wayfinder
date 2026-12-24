import AppKit

/// Publishes a file URL Finder and other apps can read when a row is dragged out.
final class FileDragWriter: NSObject, NSPasteboardWriting {
    let url: URL

    init(url: URL) {
        self.url = url
    }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        [.fileURL, NSPasteboard.PasteboardType("NSFilenamesPboardType")]
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        if type == .fileURL {
            return url.absoluteString
        }
        if type.rawValue == "NSFilenamesPboardType" {
            return [url.path]
        }
        return nil
    }
}

enum DragPasteboard {
    static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL], !urls.isEmpty {
            return urls
        }
        let filenames = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String]
        return (filenames ?? []).map { URL(fileURLWithPath: $0) }
    }

    static func wantsCopy(_ info: NSDraggingInfo) -> Bool {
        if NSEvent.modifierFlags.contains(.option) { return true }
        let mask = info.draggingSourceOperationMask
        return mask.contains(.copy) && !mask.contains(.move)
    }
}
