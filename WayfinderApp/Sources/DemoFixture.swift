import Foundation

enum DemoFixture {
    /// A tiny home folder inside the app container so UI tests can navigate
    /// without a sandbox bookmark or an Open panel.
    static func makeHome() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WayfinderUITestHome", isDirectory: true)
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        try FileManager.default.createDirectory(at: documents.appendingPathComponent("Projects"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Downloads/Inbox"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Desktop"), withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: documents.appendingPathComponent("Notes.txt"))
        try Data("zip".utf8).write(to: root.appendingPathComponent("Downloads/Archive.zip"))
        return root
    }
}
