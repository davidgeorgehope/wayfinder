import AppKit
import WayfinderCore

#if DEBUG
enum ScreenshotScene: String {
    case list
    case sunburst
    case path
    case copy
    case settings
    case onboarding
}

enum ScreenshotLaunch {
    static var isActive: Bool { LaunchFlags.screenshotDemo }

    static var scene: ScreenshotScene {
        guard let index = LaunchFlags.arguments.firstIndex(of: "--screenshot-scene"),
              LaunchFlags.arguments.indices.contains(index + 1),
              let scene = ScreenshotScene(rawValue: LaunchFlags.arguments[index + 1]) else {
            return .list
        }
        return scene
    }

    static var contentSize: NSSize? {
        guard let index = LaunchFlags.arguments.firstIndex(of: "--screenshot-size"),
              LaunchFlags.arguments.indices.contains(index + 1) else {
            return nil
        }
        let raw = LaunchFlags.arguments[index + 1].lowercased()
        let parts = raw.split(separator: "x")
        guard parts.count == 2, let width = Double(parts[0]), let height = Double(parts[1]),
              width >= 320, height >= 240 else {
            return nil
        }
        return NSSize(width: width, height: height)
    }

    static var outputPath: String? {
        guard let index = LaunchFlags.arguments.firstIndex(of: "--screenshot-out"),
              LaunchFlags.arguments.indices.contains(index + 1) else {
            return nil
        }
        return LaunchFlags.arguments[index + 1]
    }
}

enum ScreenshotDemo {
    static var isActive: Bool { ScreenshotLaunch.isActive }
    static let displayHome = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
    static let displayTravelSSD = URL(fileURLWithPath: "/Volumes/Travel SSD", isDirectory: true)
    static var demoGrantedLocations: [URL] { [displayHome] }

    private static var fixtureRoot: URL?
    private static var travelRoot: URL?

    static func prepareHome() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WayfinderScreenshotHome", isDirectory: true)
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
        fixtureRoot = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        let projects = documents.appendingPathComponent("Projects", isDirectory: true)
        let wayfinder = projects.appendingPathComponent("Wayfinder", isDirectory: true)
        let taxes = documents.appendingPathComponent("Taxes 2025", isDirectory: true)
        let receipts = taxes.appendingPathComponent("Receipts", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        let pictures = root.appendingPathComponent("Pictures", isDirectory: true)
        let vacation = pictures.appendingPathComponent("2025 Vacation", isDirectory: true)
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        let music = root.appendingPathComponent("Music", isDirectory: true)
        let travel = FileManager.default.temporaryDirectory
            .appendingPathComponent("WayfinderScreenshotTravelSSD", isDirectory: true)
        if FileManager.default.fileExists(atPath: travel.path) {
            try FileManager.default.removeItem(at: travel)
        }
        travelRoot = travel

        for folder in [desktop, documents, projects, wayfinder, taxes, receipts, downloads, pictures, vacation, movies, music, travel] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        try writeSparse("Screenshot 2026-12-18 at 09.14.22.png", in: desktop, size: 2_400_000, daysAgo: 12)
        try writeSparse("Invoice-March.pdf", in: desktop, size: 186_000, daysAgo: 40)
        try writeText("Weekend plans.txt", in: desktop, text: "Farmers market, then the ferry.", daysAgo: 3)

        try writeText("README.md", in: wayfinder, text: "# Wayfinder\nNotes for the 1.0 listing.\n", daysAgo: 2)
        try writeText("Launch checklist.md", in: wayfinder, text: "- Archive\n- Screenshots\n- Review notes\n", daysAgo: 1)
        try writeSparse("Client Brief.pdf", in: projects, size: 1_120_000, daysAgo: 18)
        try writeSparse("Roadmap.key", in: projects, size: 4_800_000, daysAgo: 9)
        try writeSparse("Resume.docx", in: documents, size: 92_000, daysAgo: 60)
        try writeSparse("Lease.pdf", in: documents, size: 540_000, daysAgo: 120)
        try writeSparse("W-2.pdf", in: taxes, size: 210_000, daysAgo: 80)
        try writeSparse("1099-INT.pdf", in: taxes, size: 88_000, daysAgo: 80)
        try writeSparse("Hardware Store.pdf", in: receipts, size: 64_000, daysAgo: 22)
        try writeSparse("Train tickets.pdf", in: receipts, size: 41_000, daysAgo: 21)

        try writeSparse("Travel Photos.zip", in: downloads, size: 1_280_000_000, daysAgo: 6)
        try writeSparse("Boarding Pass.pdf", in: downloads, size: 320_000, daysAgo: 5)
        try writeSparse("App Icon.sketch", in: downloads, size: 3_600_000, daysAgo: 14)

        try writeSparse("IMG_1042.HEIC", in: vacation, size: 3_800_000, daysAgo: 30)
        try writeSparse("IMG_1043.HEIC", in: vacation, size: 4_100_000, daysAgo: 30)
        try writeSparse("IMG_1108.HEIC", in: vacation, size: 3_200_000, daysAgo: 29)
        try writeSparse("Harbor at dusk.jpg", in: pictures, size: 5_400_000, daysAgo: 45)

        try writeSparse("Family Reunion.mov", in: movies, size: 2_150_000_000, daysAgo: 50)
        try writeSparse("Kitchen playlist.m4a", in: music, size: 8_600_000, daysAgo: 11)
        try writeSparse("Voice memo.m4a", in: music, size: 1_400_000, daysAgo: 4)

        try FileManager.default.createDirectory(at: travel.appendingPathComponent("Backup 2026-11"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: travel.appendingPathComponent("Camera/RAW"), withIntermediateDirectories: true)
        try writeSparse("Disk Image.dmg", in: travel, size: 640_000_000, daysAgo: 16)
        try writeSparse("Camera/RAW/DSC_2201.NEF", in: travel, size: 28_000_000, daysAgo: 16)
        try writeSparse("Backup 2026-11/Documents.zip", in: travel, size: 420_000_000, daysAgo: 40)
        return root
    }

    static func travelVolume() -> (name: String, url: URL)? {
        guard let travelRoot else { return nil }
        return ("Travel SSD", travelRoot)
    }

    static func macintoshHD(home: URL) -> (name: String, url: URL) {
        ("Macintosh HD", home)
    }

    static func displayPath(for url: URL) -> String {
        guard isActive, let fixtureRoot else { return url.path }
        let path = url.standardizedFileURL.path
        let homePath = fixtureRoot.standardizedFileURL.path
        if path == homePath { return displayHome.path }
        if path.hasPrefix(homePath + "/") {
            return displayHome.path + String(path.dropFirst(homePath.count))
        }
        if let travelRoot {
            let travelPath = travelRoot.standardizedFileURL.path
            if path == travelPath { return displayTravelSSD.path }
            if path.hasPrefix(travelPath + "/") {
                return displayTravelSSD.path + String(path.dropFirst(travelPath.count))
            }
        }
        return url.path
    }

    static func listFolder(in home: URL) -> URL {
        home.appendingPathComponent("Documents/Projects", isDirectory: true)
    }

    static func listSelection(in home: URL) -> URL {
        home.appendingPathComponent("Documents/Projects/Client Brief.pdf")
    }

    /// Renders the window at 2x into a PNG. Toolbar and source-list chrome can
    /// come out incomplete with `cacheDisplay`; the written path is still printed.
    @discardableResult
    static func writePNG(of window: NSWindow, to path: String) throws -> String {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let view = window.contentView else {
            throw NSError(domain: "WayfinderScreenshot", code: 1, userInfo: [NSLocalizedDescriptionKey: "The window has no content view."])
        }
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((bounds.width * scale).rounded()),
            pixelsHigh: Int((bounds.height * scale).rounded()),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "WayfinderScreenshot", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not create a 2x bitmap."])
        }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "WayfinderScreenshot", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not encode the PNG."])
        }
        let destination = writableURL(for: path)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        print(destination.path)
        fflush(stdout)
        return destination.path
    }

    private static func writableURL(for path: String) -> URL {
        let requested = URL(fileURLWithPath: path)
        let folder = requested.deletingLastPathComponent()
        if FileManager.default.isWritableFile(atPath: folder.path) || folder.path == "/" {
            if FileManager.default.isWritableFile(atPath: folder.path) {
                return requested
            }
        }
        let fallback = FileManager.default.temporaryDirectory.appendingPathComponent(requested.lastPathComponent)
        return fallback
    }

    private static func writeText(_ name: String, in folder: URL, text: String, daysAgo: Int) throws {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        try stamp(url, daysAgo: daysAgo)
    }

    private static func writeSparse(_ name: String, in folder: URL, size: UInt64, daysAgo: Int) throws {
        let url = folder.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: size)
        try handle.close()
        try stamp(url, daysAgo: daysAgo)
    }

    private static func stamp(_ url: URL, daysAgo: Int) throws {
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

final class ScreenshotFileAccess: FileAccess {
    private let inner = DirectFileAccess()
    private let granted: [URL]

    init(granted: [URL]) {
        self.granted = granted
    }

    func contents(of url: URL, includingHidden: Bool, cancellation: IOCancellation) async throws -> [DirectoryItem] {
        try await inner.contents(of: url, includingHidden: includingHidden, cancellation: cancellation)
    }

    func childFolderNames(in url: URL) throws -> [String] {
        try inner.childFolderNames(in: url)
    }

    func folderExists(at url: URL) async -> Bool {
        await inner.folderExists(at: url)
    }

    func accessStatus(for url: URL) -> AccessStatus {
        inner.accessStatus(for: url)
    }

    func grant(_ url: URL) throws {
        try inner.grant(url)
    }

    func grantedLocations() -> [URL] {
        granted
    }

    func revoke(_ url: URL) {}

    func restorePersistedAccess() -> RestoreReport {
        RestoreReport(restored: granted.count, failed: 0)
    }
}
#endif
