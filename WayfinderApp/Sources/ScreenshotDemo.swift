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
            desktop.appendingPathComponent("Shots"),
            documents.appendingPathComponent("Taxes"),
            documents.appendingPathComponent("Taxes/Receipts"),
            documents.appendingPathComponent("Letters"),
            documents.appendingPathComponent("Work"),
            documents.appendingPathComponent("Backups"),
            projects.appendingPathComponent("Harbor"),
            projects.appendingPathComponent("Clients"),
            projects.appendingPathComponent("Archive"),
            downloads.appendingPathComponent("Installers"),
            downloads.appendingPathComponent("Backups"),
            downloads.appendingPathComponent("Mail"),
            pictures.appendingPathComponent("Trips"),
            pictures.appendingPathComponent("Trips/Day 1"),
            pictures.appendingPathComponent("Trips/Day 2"),
            pictures.appendingPathComponent("Raw"),
            pictures.appendingPathComponent("Family"),
            pictures.appendingPathComponent("Walls"),
            movies.appendingPathComponent("Edits"),
            movies.appendingPathComponent("Home"),
            movies.appendingPathComponent("Clips"),
            movies.appendingPathComponent("Screen"),
            music.appendingPathComponent("Albums"),
            music.appendingPathComponent("Lists"),
            music.appendingPathComponent("Memos"),
            travel.appendingPathComponent("Backups"),
            travel.appendingPathComponent("Raw")
        ]
        for folder in folders {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        try writeSparse("Invoice-March.pdf", in: desktop, size: 186_000, daysAgo: 40, hour: 9)
        try writeSparse("Lease addendum.pdf", in: desktop, size: 240_000, daysAgo: 18, hour: 14)
        try writeText("Weekend plans.txt", in: desktop, text: "Farmers market, then the ferry.", daysAgo: 3, hour: 19)
        try writeSparse("Budget.csv", in: desktop, size: 84_000, daysAgo: 7, hour: 11)
        try writeSparse("Inbox/Boarding Pass.pdf", in: desktop, size: 320_000, daysAgo: 5, hour: 8)
        try writeSparse("Receipts/Hardware Store.pdf", in: desktop, size: 64_000, daysAgo: 22, hour: 16)
        try writeSparse("Shots/Shot 09.14.png", in: desktop, size: 2_400_000, daysAgo: 12, hour: 9)
        try writeSparse("Shots/Shot 16.02.png", in: desktop, size: 1_800_000, daysAgo: 9, hour: 16)
        try writeSparse("Inbox/Notes.zip", in: desktop, size: 2_600_000_000, daysAgo: 11, hour: 18)

        try writeSparse("Resume.rtf", in: documents, size: 92_000, daysAgo: 60, hour: 10)
        try writeSparse("Lease.pdf", in: documents, size: 540_000, daysAgo: 120, hour: 15)
        try writeSparse("Notes.txt", in: documents, size: 12_000, daysAgo: 2, hour: 21)
        try writeSparse("Taxes/W-2.pdf", in: documents, size: 210_000, daysAgo: 80, hour: 13)
        try writeSparse("Taxes/1099.pdf", in: documents, size: 88_000, daysAgo: 80, hour: 13)
        try writeSparse("Taxes/Receipts/Train.pdf", in: documents, size: 41_000, daysAgo: 21, hour: 18)
        try writeSparse("Letters/Landlord.rtf", in: documents, size: 48_000, daysAgo: 33, hour: 12)
        try writeSparse("Work/Offer.pdf", in: documents, size: 160_000, daysAgo: 200, hour: 9)
        try writeSparse("Backups/Mail.zip", in: documents, size: 6_400_000_000, daysAgo: 26, hour: 4)
        try writeSparse("Backups/Photos.zip", in: documents, size: 4_800_000_000, daysAgo: 48, hour: 5)
        try writeSparse("Backups/Work.zip", in: documents, size: 3_200_000_000, daysAgo: 35, hour: 6)

        try writeSparse("Client Brief.pdf", in: projects, size: 1_120_000, daysAgo: 18, hour: 10)
        try writeSparse("Site survey.pdf", in: projects, size: 2_400_000, daysAgo: 11, hour: 15)
        try writeSparse("Mood board.jpg", in: projects, size: 6_200_000, daysAgo: 14, hour: 17)
        try writeSparse("Hero still.png", in: projects, size: 3_100_000, daysAgo: 8, hour: 12)
        try writeSparse("Budget.csv", in: projects, size: 128_000, daysAgo: 6, hour: 9)
        try writeSparse("Schedule.csv", in: projects, size: 76_000, daysAgo: 4, hour: 16)
        try writeSparse("Meeting notes.rtf", in: projects, size: 54_000, daysAgo: 1, hour: 18)
        try writeSparse("Scope.rtf", in: projects, size: 88_000, daysAgo: 20, hour: 11)
        try writeText("README.md", in: projects, text: readmeText(), daysAgo: 2, hour: 8)
        try writeSparse("Assets.zip", in: projects, size: 420_000_000, daysAgo: 9, hour: 20)
        try writeSparse("Invoice draft.pdf", in: projects, size: 210_000, daysAgo: 3, hour: 13)
        try writeSparse("Palette.png", in: projects, size: 1_600_000, daysAgo: 7, hour: 15)
        try writeSparse("Timeline.csv", in: projects, size: 64_000, daysAgo: 10, hour: 9)
        try writeSparse("Kickoff notes.txt", in: projects, size: 42_000, daysAgo: 21, hour: 16)
        try writeSparse("Photos.zip", in: projects, size: 86_000_000, daysAgo: 12, hour: 19)
        try writeSparse("Wireframes.pdf", in: projects, size: 3_400_000, daysAgo: 15, hour: 11)
        try writeSparse("Harbor/Floor plan.pdf", in: projects, size: 1_800_000, daysAgo: 16, hour: 14)
        try writeSparse("Clients/Invoice 1042.pdf", in: projects, size: 96_000, daysAgo: 5, hour: 10)
        try writeSparse("Archive/Old brief.pdf", in: projects, size: 740_000, daysAgo: 90, hour: 13)

        // Path scene lists Downloads, so keep 16+ varied items.
        try writeSparse("Travel.zip", in: downloads, size: 7_200_000_000, daysAgo: 6, hour: 22)
        try writeSparse("Board.pdf", in: downloads, size: 320_000, daysAgo: 5, hour: 8)
        try writeSparse("Sketch.png", in: downloads, size: 3_600_000, daysAgo: 14, hour: 19)
        try writeSparse("Notes.txt", in: downloads, size: 18_000, daysAgo: 2, hour: 11)
        try writeSparse("Rates.csv", in: downloads, size: 42_000, daysAgo: 9, hour: 15)
        try writeSparse("Draft.rtf", in: downloads, size: 66_000, daysAgo: 4, hour: 17)
        try writeSparse("Cover.jpg", in: downloads, size: 2_800_000, daysAgo: 7, hour: 13)
        try writeSparse("Pack.zip", in: downloads, size: 1_400_000_000, daysAgo: 18, hour: 20)
        try writeSparse("Guide.pdf", in: downloads, size: 880_000, daysAgo: 12, hour: 10)
        try writeSparse("Map.png", in: downloads, size: 4_100_000, daysAgo: 3, hour: 16)
        try writeSparse("Brief.pdf", in: downloads, size: 540_000, daysAgo: 8, hour: 9)
        try writeSparse("Theme.mp3", in: downloads, size: 12_000_000, daysAgo: 6, hour: 18)
        try writeSparse("Sheet.csv", in: downloads, size: 28_000, daysAgo: 1, hour: 12)
        try writeSparse("Old.zip", in: downloads, size: 3_400_000_000, daysAgo: 55, hour: 5)
        try writeSparse("Installers/Editor.zip", in: downloads, size: 5_600_000_000, daysAgo: 40, hour: 19)
        try writeSparse("Installers/Fonts.zip", in: downloads, size: 820_000_000, daysAgo: 33, hour: 8)
        try writeSparse("Backups/2025.zip", in: downloads, size: 6_800_000_000, daysAgo: 80, hour: 4)
        try writeSparse("Backups/2024.zip", in: downloads, size: 4_200_000_000, daysAgo: 200, hour: 3)
        try writeSparse("Mail/Contract.pdf", in: downloads, size: 640_000, daysAgo: 13, hour: 11)
        try writeSparse("Mail/Scan.pdf", in: downloads, size: 1_100_000, daysAgo: 15, hour: 14)

        try writeSparse("Harbor.jpg", in: pictures, size: 5_400_000, daysAgo: 45, hour: 19)
        try writeSparse("Trips/Day 1/IMG_1042.jpg", in: pictures, size: 3_800_000, daysAgo: 30, hour: 10)
        try writeSparse("Trips/Day 1/IMG_1043.jpg", in: pictures, size: 4_100_000, daysAgo: 30, hour: 11)
        try writeSparse("Trips/Day 2/IMG_1108.jpg", in: pictures, size: 3_200_000, daysAgo: 29, hour: 15)
        try writeSparse("Trips/Day 2/Selects.zip", in: pictures, size: 6_400_000_000, daysAgo: 29, hour: 16)
        try writeSparse("Trips/Selects.zip", in: pictures, size: 5_100_000_000, daysAgo: 28, hour: 18)
        try writeSparse("Raw/Frame 01.jpg", in: pictures, size: 7_200_000_000, daysAgo: 27, hour: 12)
        try writeSparse("Raw/Frame 02.jpg", in: pictures, size: 6_100_000_000, daysAgo: 27, hour: 13)
        try writeSparse("Raw/Frame 03.jpg", in: pictures, size: 4_900_000_000, daysAgo: 26, hour: 14)
        try writeSparse("Raw/Selects.zip", in: pictures, size: 4_400_000_000, daysAgo: 26, hour: 17)
        try writeSparse("Family/Reunion.jpg", in: pictures, size: 8_200_000, daysAgo: 70, hour: 18)
        try writeSparse("Family/Album.zip", in: pictures, size: 5_800_000_000, daysAgo: 68, hour: 20)
        try writeSparse("Walls/Coast.png", in: pictures, size: 12_000_000, daysAgo: 50, hour: 21)
        try writeSparse("Walls/Dusk.png", in: pictures, size: 9_400_000, daysAgo: 49, hour: 22)
        try writeSparse("Walls/Pack.zip", in: pictures, size: 3_600_000_000, daysAgo: 47, hour: 19)

        // 17 items: 4 folders and 13 clips from 200 MB to 8 GB.
        try writeSparse("Harbor.mov", in: movies, size: 7_400_000_000, daysAgo: 33, hour: 17)
        try writeSparse("Reel.mov", in: movies, size: 6_200_000_000, daysAgo: 21, hour: 20)
        try writeSparse("Walk.mp4", in: movies, size: 4_800_000_000, daysAgo: 18, hour: 16)
        try writeSparse("Night.mov", in: movies, size: 3_600_000_000, daysAgo: 14, hour: 22)
        try writeSparse("Market.mp4", in: movies, size: 2_700_000_000, daysAgo: 11, hour: 12)
        try writeSparse("Ferry.mov", in: movies, size: 1_900_000_000, daysAgo: 9, hour: 15)
        try writeSparse("Take 4.mp4", in: movies, size: 1_200_000_000, daysAgo: 6, hour: 19)
        try writeSparse("Take 2.mov", in: movies, size: 740_000_000, daysAgo: 5, hour: 10)
        try writeSparse("Take 1.mp4", in: movies, size: 280_000_000, daysAgo: 4, hour: 9)
        try writeSparse("Dawn.mov", in: movies, size: 2_400_000_000, daysAgo: 19, hour: 7)
        try writeSparse("Pier.mp4", in: movies, size: 1_500_000_000, daysAgo: 13, hour: 18)
        try writeSparse("Rain.mov", in: movies, size: 860_000_000, daysAgo: 8, hour: 21)
        try writeSparse("Loop.mp4", in: movies, size: 410_000_000, daysAgo: 2, hour: 11)
        try writeSparse("Edits/Cut.mov", in: movies, size: 5_100_000_000, daysAgo: 8, hour: 21)
        try writeSparse("Edits/Grade.mp4", in: movies, size: 2_200_000_000, daysAgo: 7, hour: 18)
        try writeSparse("Home/Birthday.mov", in: movies, size: 3_300_000_000, daysAgo: 110, hour: 19)
        try writeSparse("Clips/B-roll.mov", in: movies, size: 1_600_000_000, daysAgo: 16, hour: 14)
        try writeSparse("Screen/Demo.mov", in: movies, size: 980_000_000, daysAgo: 3, hour: 14)

        try writeSparse("Kitchen.mp3", in: music, size: 86_000_000, daysAgo: 11, hour: 8)
        try writeSparse("Memo.mp3", in: music, size: 14_000_000, daysAgo: 4, hour: 7)
        try writeSparse("Albums/Night.mp3", in: music, size: 4_200_000_000, daysAgo: 90, hour: 23)
        try writeSparse("Albums/Live.mp3", in: music, size: 5_600_000_000, daysAgo: 44, hour: 21)
        try writeSparse("Albums/Demo.mp3", in: music, size: 3_100_000_000, daysAgo: 60, hour: 20)
        try writeSparse("Albums/Session.mp3", in: music, size: 4_700_000_000, daysAgo: 38, hour: 22)
        try writeSparse("Lists/Road.mp3", in: music, size: 2_800_000_000, daysAgo: 17, hour: 9)
        try writeSparse("Lists/Sunday.mp3", in: music, size: 180_000_000, daysAgo: 15, hour: 10)
        try writeSparse("Memos/Idea.mp3", in: music, size: 6_000_000, daysAgo: 1, hour: 22)

        try writeSparse("Disk.zip", in: travel, size: 640_000_000, daysAgo: 16, hour: 6)
        try writeSparse("Raw/DSC_2201.jpg", in: travel, size: 28_000_000, daysAgo: 16, hour: 18)
        try writeSparse("Backups/Docs.zip", in: travel, size: 420_000_000, daysAgo: 40, hour: 3)

        try stampFoldersDeepestFirst(under: root)
        try stampFoldersDeepestFirst(under: travel)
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
        home.appendingPathComponent("Downloads", isDirectory: true)
    }

    static func copyFolder(in home: URL) -> URL {
        home.appendingPathComponent("Movies", isDirectory: true)
    }

    static func copyFileName() -> String { "Incoming.mov" }

    static func copyFileSize() -> Int64 { 3_200_000_000 }

    private static func readmeText() -> String {
        let line = "Harbor site rebuild notes for the listing, shots, and review.\n"
        return String(repeating: line, count: 80)
    }

    private static func writeText(_ name: String, in folder: URL, text: String, daysAgo: Int, hour: Int) throws {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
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

    private static func stampFoldersDeepestFirst(under root: URL) throws {
        var folders: [URL] = [root]
        if let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let url as URL in enumerator {
                let values = try url.resourceValues(forKeys: [.isDirectoryKey])
                if values.isDirectory == true {
                    folders.append(url)
                }
            }
        }
        folders.sort { lhs, rhs in
            lhs.pathComponents.count > rhs.pathComponents.count
        }
        for folder in folders {
            let name = folder.lastPathComponent
            try stamp(folder, daysAgo: folderDays(name), hour: folderHour(name))
        }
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
        abs(name.utf8.reduce(0) { ($0 &* 31) &+ Int($1) } % 80) + 1
    }

    private static func folderHour(_ name: String) -> Int {
        abs(name.utf8.reduce(0) { ($0 &* 17) &+ Int($1) } % 14) + 8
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
