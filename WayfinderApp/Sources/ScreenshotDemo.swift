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
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        let pictures = root.appendingPathComponent("Pictures", isDirectory: true)
        let movies = root.appendingPathComponent("Movies", isDirectory: true)
        let music = root.appendingPathComponent("Music", isDirectory: true)
        let travel = FileManager.default.temporaryDirectory
            .appendingPathComponent("WayfinderScreenshotTravelSSD", isDirectory: true)
        if FileManager.default.fileExists(atPath: travel.path) {
            try FileManager.default.removeItem(at: travel)
        }
        travelRoot = travel

        let folders = [
            desktop, documents, projects, downloads, pictures, movies, music, travel,
            desktop.appendingPathComponent("Inbox"),
            desktop.appendingPathComponent("Receipts"),
            desktop.appendingPathComponent("Screenshots"),
            documents.appendingPathComponent("Taxes 2025"),
            documents.appendingPathComponent("Taxes 2025/Receipts"),
            documents.appendingPathComponent("Letters"),
            documents.appendingPathComponent("Work"),
            projects.appendingPathComponent("Harbor Site"),
            projects.appendingPathComponent("Client Work"),
            projects.appendingPathComponent("Archive"),
            downloads.appendingPathComponent("Installers"),
            downloads.appendingPathComponent("Mail Attachments"),
            downloads.appendingPathComponent("Old"),
            pictures.appendingPathComponent("Iceland 2026"),
            pictures.appendingPathComponent("Iceland 2026/Day 1"),
            pictures.appendingPathComponent("Iceland 2026/Day 2"),
            pictures.appendingPathComponent("Family"),
            pictures.appendingPathComponent("Wallpapers"),
            movies.appendingPathComponent("Home Videos"),
            movies.appendingPathComponent("Exports"),
            movies.appendingPathComponent("Screen Recordings"),
            music.appendingPathComponent("Albums"),
            music.appendingPathComponent("Playlists"),
            music.appendingPathComponent("Voice Memos"),
            travel.appendingPathComponent("Backup 2026-11"),
            travel.appendingPathComponent("Camera/RAW")
        ]
        for folder in folders {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try stamp(folder, daysAgo: folderDays(folder.lastPathComponent), hour: folderHour(folder.lastPathComponent))
        }

        try writeSparse("Invoice-March.pdf", in: desktop, size: 186_000, daysAgo: 40, hour: 9)
        try writeSparse("Lease addendum.pdf", in: desktop, size: 240_000, daysAgo: 18, hour: 14)
        try writeText("Weekend plans.txt", in: desktop, text: "Farmers market, then the ferry.", daysAgo: 3, hour: 19)
        try writeSparse("Budget.xlsx", in: desktop, size: 84_000, daysAgo: 7, hour: 11)
        try writeSparse("Inbox/Boarding Pass.pdf", in: desktop, size: 320_000, daysAgo: 5, hour: 8)
        try writeSparse("Receipts/Hardware Store.pdf", in: desktop, size: 64_000, daysAgo: 22, hour: 16)
        try writeSparse("Screenshots/Screenshot 2026-12-18 at 09.14.22.png", in: desktop, size: 2_400_000, daysAgo: 12, hour: 9)
        try writeSparse("Screenshots/Screenshot 2026-12-21 at 16.02.11.png", in: desktop, size: 1_800_000, daysAgo: 9, hour: 16)

        try writeSparse("Resume.docx", in: documents, size: 92_000, daysAgo: 60, hour: 10)
        try writeSparse("Lease.pdf", in: documents, size: 540_000, daysAgo: 120, hour: 15)
        try writeSparse("Notes.txt", in: documents, size: 12_000, daysAgo: 2, hour: 21)
        try writeSparse("Taxes 2025/W-2.pdf", in: documents, size: 210_000, daysAgo: 80, hour: 13)
        try writeSparse("Taxes 2025/1099-INT.pdf", in: documents, size: 88_000, daysAgo: 80, hour: 13)
        try writeSparse("Taxes 2025/Receipts/Train tickets.pdf", in: documents, size: 41_000, daysAgo: 21, hour: 18)
        try writeSparse("Letters/Landlord reply.docx", in: documents, size: 48_000, daysAgo: 33, hour: 12)
        try writeSparse("Work/Offer letter.pdf", in: documents, size: 160_000, daysAgo: 200, hour: 9)

        // 16-20 varied items for the list scene.
        try writeSparse("Client Brief.pdf", in: projects, size: 1_120_000, daysAgo: 18, hour: 10)
        try writeSparse("Site survey.pdf", in: projects, size: 2_400_000, daysAgo: 11, hour: 15)
        try writeSparse("Mood board.jpg", in: projects, size: 6_200_000, daysAgo: 14, hour: 17)
        try writeSparse("Hero still.png", in: projects, size: 3_100_000, daysAgo: 8, hour: 12)
        try writeSparse("Budget.xlsx", in: projects, size: 128_000, daysAgo: 6, hour: 9)
        try writeSparse("Schedule.xlsx", in: projects, size: 76_000, daysAgo: 4, hour: 16)
        try writeSparse("Meeting notes.docx", in: projects, size: 54_000, daysAgo: 1, hour: 18)
        try writeSparse("Scope.docx", in: projects, size: 88_000, daysAgo: 20, hour: 11)
        try writeText("README.md", in: projects, text: "Harbor site rebuild notes.\n", daysAgo: 2, hour: 8)
        try writeSparse("Assets.zip", in: projects, size: 420_000_000, daysAgo: 9, hour: 20)
        try writeSparse("Invoice draft.pdf", in: projects, size: 210_000, daysAgo: 3, hour: 13)
        try writeSparse("Palette.png", in: projects, size: 1_600_000, daysAgo: 7, hour: 15)
        try writeSparse("Timeline.xlsx", in: projects, size: 64_000, daysAgo: 10, hour: 9)
        try writeSparse("Kickoff notes.docx", in: projects, size: 42_000, daysAgo: 21, hour: 16)
        try writeSparse("Photos.zip", in: projects, size: 86_000_000, daysAgo: 12, hour: 19)
        try writeSparse("Wireframes.pdf", in: projects, size: 3_400_000, daysAgo: 15, hour: 11)
        try writeSparse("Harbor Site/Floor plan.pdf", in: projects, size: 1_800_000, daysAgo: 16, hour: 14)
        try writeSparse("Client Work/Invoice 1042.pdf", in: projects, size: 96_000, daysAgo: 5, hour: 10)
        try writeSparse("Archive/Old brief.pdf", in: projects, size: 740_000, daysAgo: 90, hour: 13)

        try writeSparse("Travel Photos.zip", in: downloads, size: 18_400_000_000, daysAgo: 6, hour: 22)
        try writeSparse("macOS Installer.dmg", in: downloads, size: 12_200_000_000, daysAgo: 28, hour: 7)
        try writeSparse("Boarding Pass.pdf", in: downloads, size: 320_000, daysAgo: 5, hour: 8)
        try writeSparse("Installers/Editor.dmg", in: downloads, size: 1_400_000_000, daysAgo: 40, hour: 19)
        try writeSparse("Mail Attachments/Contract.pdf", in: downloads, size: 640_000, daysAgo: 13, hour: 11)
        try writeSparse("Old/Archive 2024.zip", in: downloads, size: 3_600_000_000, daysAgo: 200, hour: 4)

        try writeSparse("Harbor at dusk.jpg", in: pictures, size: 5_400_000, daysAgo: 45, hour: 19)
        try writeSparse("Iceland 2026/Day 1/IMG_1042.HEIC", in: pictures, size: 3_800_000, daysAgo: 30, hour: 10)
        try writeSparse("Iceland 2026/Day 1/IMG_1043.HEIC", in: pictures, size: 4_100_000, daysAgo: 30, hour: 11)
        try writeSparse("Iceland 2026/Day 2/IMG_1108.HEIC", in: pictures, size: 3_200_000, daysAgo: 29, hour: 15)
        try writeSparse("Iceland 2026/Day 2/IMG_1114.HEIC", in: pictures, size: 28_000_000_000, daysAgo: 29, hour: 16)
        try writeSparse("Family/Reunion.jpg", in: pictures, size: 8_200_000, daysAgo: 70, hour: 18)
        try writeSparse("Wallpapers/Coast.png", in: pictures, size: 12_000_000, daysAgo: 50, hour: 21)
        try writeSparse("Family/Album export.zip", in: pictures, size: 14_000_000_000, daysAgo: 68, hour: 20)

        try writeSparse("Family Reunion.mov", in: movies, size: 42_000_000_000, daysAgo: 50, hour: 20)
        try writeSparse("Harbor walk.mov", in: movies, size: 18_500_000_000, daysAgo: 33, hour: 17)
        try writeSparse("Home Videos/Birthday.mov", in: movies, size: 9_400_000_000, daysAgo: 110, hour: 19)
        try writeSparse("Exports/Trailer.mp4", in: movies, size: 2_200_000_000, daysAgo: 12, hour: 22)
        try writeSparse("Screen Recordings/Demo take 3.mov", in: movies, size: 1_100_000_000, daysAgo: 4, hour: 14)

        try writeSparse("Kitchen playlist.m4a", in: music, size: 86_000_000, daysAgo: 11, hour: 8)
        try writeSparse("Voice memo.m4a", in: music, size: 14_000_000, daysAgo: 4, hour: 7)
        try writeSparse("Albums/Night Drive.m4a", in: music, size: 420_000_000, daysAgo: 90, hour: 23)
        try writeSparse("Playlists/Sunday.m4a", in: music, size: 180_000_000, daysAgo: 15, hour: 10)
        try writeSparse("Voice Memos/Idea.m4a", in: music, size: 6_000_000, daysAgo: 1, hour: 22)
        try writeSparse("Albums/Live set.wav", in: music, size: 8_400_000_000, daysAgo: 44, hour: 21)

        try writeSparse("Disk Image.dmg", in: travel, size: 640_000_000, daysAgo: 16, hour: 6)
        try writeSparse("Camera/RAW/DSC_2201.NEF", in: travel, size: 28_000_000, daysAgo: 16, hour: 18)
        try writeSparse("Backup 2026-11/Documents.zip", in: travel, size: 420_000_000, daysAgo: 40, hour: 3)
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

    static func pathFolder(in home: URL) -> URL {
        home.appendingPathComponent("Documents/Projects", isDirectory: true)
    }

    static func copyFolder(in home: URL) -> URL {
        home.appendingPathComponent("Movies", isDirectory: true)
    }

    static func copyFileName() -> String { "Family Reunion.mov" }

    static func copyFileSize() -> Int64 { 42_000_000_000 }

    private static func writeText(_ name: String, in folder: URL, text: String, daysAgo: Int, hour: Int) throws {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        try stamp(url, daysAgo: daysAgo, hour: hour)
    }

    private static func writeSparse(_ name: String, in folder: URL, size: UInt64, daysAgo: Int, hour: Int) throws {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: size)
        try handle.close()
        try stamp(url, daysAgo: daysAgo, hour: hour)
    }

    private static func stamp(_ url: URL, daysAgo: Int, hour: Int) throws {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = hour
        parts.minute = (hour * 7) % 60
        let date = calendar.date(from: parts) ?? day
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private static func folderDays(_ name: String) -> Int {
        abs(name.hashValue % 80) + 1
    }

    private static func folderHour(_ name: String) -> Int {
        abs(name.hashValue % 14) + 8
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
