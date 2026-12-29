# ADR 0001: Stack, startup budget, watching, and Mac App Store permissions

- Status: Accepted
- Date: 2026-12-17

## Context

Wayfinder is a native file manager. The first slice has to stay responsive while listing folders, and it has to ship where David wants it: the Mac App Store.

The App Store requires the App Sandbox. A sandboxed app cannot read Home, Desktop, Documents, Downloads, or mounted volumes until the user grants those locations. Grants have to be persisted with app-scoped security-scoped bookmarks or they disappear on the next launch. Features that need unsandboxed process control (opening Terminal or an editor as a child process, ejecting a local disk) are not available to a Mac App Store build.

A Rust core or a cross-platform UI toolkit would add a second language and a non-native shell before the navigation problems in #1 and #2 are even visible. Directory listing through `FileManager` and `URLResourceKey`, off the main thread, is the right first implementation. A lower-level scanner such as `getattrlistbulk` can wait for the disk-space explorer, where it actually changes the design.

## Decision

- **Language and UI:** Swift and AppKit. `NSTableView` lists files, `NSSplitViewController` holds the sidebar and the list, and `NSToolbar` holds Back, Forward, Up, and Home. SwiftUI is limited to isolated panels (Settings now, the sunburst view later).
- **Deployment target:** macOS 14.0 (Sonoma).
- **Layout:** `Packages/WayfinderCore` is a Foundation library (navigation, paths, sorting, `FileAccess`, bookmarks, view settings). `WayfinderApp` is the AppKit target in the checked-in `Wayfinder.xcodeproj`. Core tests do not need windows or Open panels.
- **Distribution:** Mac App Store from the first build. The app is sandboxed:
  - `com.apple.security.app-sandbox`
  - `com.apple.security.files.user-selected.read-write`
  - `com.apple.security.files.bookmarks.app-scope`
- **Default file access:** `SandboxedFileAccess`. It stores `URL.bookmarkData(options: [.withSecurityScope])` and calls `startAccessingSecurityScopedResource()` on launch. `DirectFileAccess` stays in the package for unit tests and the UI-test fixture. It is not the shipping default.
- **First launch:** the window appears immediately. If Home is not covered by a bookmark, the list shows **Grant access to your Home folder** and opens `NSOpenPanel` at the real `/Users/<name>` home only after the user asks. One grant of `~` covers Desktop, Documents, and Downloads. The app container does not need a grant. Settings ▸ Folder Access lists grants, with Revoke and Grant Another Folder….
- **Deferred on the Mac App Store build:** Open in Terminal, Open in Editor, and ejecting local disks. Those need process or disk rights the sandbox does not allow. They stay out until there is a sandbox-safe design.
- **View settings:** global defaults and explicit per-folder overrides live in the app's own defaults (`ViewSettingsStore`). Overrides are keyed by volume identity plus the path inside that volume, so a remounted external drive keeps its view. Wayfinder does not write `.DS_Store`.
- **Identity:** the app is named Wayfinder, uses a compass mark (teal field, amber needle), and does not reuse Finder's icon, name, or sidebar contents (no AirDrop, tags, or shared devices). That keeps the UI clear of App Store Guideline 5.2.5.

## Cold start

Budget: a usable window in **under 500 ms** from process main.

The app shows the window before it resolves bookmarks or enumerates Home. `LaunchTimer` logs the elapsed milliseconds when the first window is ordered front. Bookmark restore and the directory read run after that, off the main thread for the directory read. The official measurement is Instruments' App Launch template on a Mac; the log is the in-app signal. This repository's Linux environment cannot record that sample.

## Filesystem watching

- Local volumes: FSEvents on the open folder (`FSEventStreamCreate`), coalesced to a single reload.
- Network and other non-local volumes: poll about every 3 seconds. FSEvents is unreliable on many network shares.
- Enumeration, icon loading, disk-space scans, and file operations stay off the main thread, on a queue isolated by volume. A generation token drops results for a folder the user has already left. Long copies report progress and can be cancelled.
- `/Volumes/…` listings, thumbnails, and scans time out after a few seconds with no progress. The window shows that the location is not responding, with Retry and Leave This Location. Unmount shows a disconnected state; remount reopens the last folder when it still exists.
- A sandboxed build still needs the user to grant a share or external disk. Wayfinder does not add network or temporary-exception entitlements to browse a volume the system has already mounted.

## Consequences

- Every protected folder shows a grant state until the user picks it in the Open panel. That is the sandbox, made explicit instead of a dead end.
- Unit tests drive `SandboxedFileAccess` with an in-memory bookmark store and a fake coder, so they never open a panel.
- UI tests launch with `--ui-testing` (a folder inside the app container and `DirectFileAccess`) or `--fresh-access` (empty bookmarks, so the grant button is on screen). Both flags exist only in Debug builds.
- Release archives turn on Hardened Runtime and Automatic signing with Team ID `4P2629648N`. Day-to-day `xcodebuild test` and CI use ad-hoc signing so the project builds with no development team. Archive and export steps are in [docs/app-store-archive.md](../app-store-archive.md).
- A direct, non-sandboxed distribution is not the plan. The `FileAccess` protocol still keeps that door from requiring a rewrite if it is ever revisited.

## Alternatives considered

- **Rust core plus AppKit.** Real payoff for the sunburst scanner, not for Back/Forward/Home. Rejected for the first slice.
- **SwiftUI for the whole window.** Weaker fit for a dense file table, toolbar items that must stay put, and side-mouse events.
- **Direct Developer ID distribution first.** Superseded. The Mac App Store is the shipping target, so the sandbox is on from the start.
- **Temporary exception entitlements for Desktop and Documents.** They fight the "user grants a folder" model and are a poor match for Home plus external volumes. Bookmarks cover those with one code path.
