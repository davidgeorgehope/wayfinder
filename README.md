# wayfinder

A better file manager for macOS. Finder replacement, built from scratch.

## Why

macOS Finder is hard to move around in: going back and forward between folders, or up and down a level, takes more effort than it should, and getting to your Home folder means going up to the menu bar. Wayfinder aims to fix that and the other long-standing Finder annoyances, and to build in a Diskitude-style pie chart disk space explorer.

## Core pillars

1. **Effortless navigation**: prominent Back, Forward and Up buttons, mouse side buttons, and sensible keyboard shortcuts for moving between folders and up/down levels.
2. **One-click Home**: a Home button and a clickable, editable path breadcrumb bar, so you never have to use the menu bar to get to `~`.
3. **Disk space explorer**: switch any folder into an interactive Diskitude-style concentric pie / sunburst view to see what's taking up space and drill into it.
4. **Predictable and fast**: real cut & paste, sane Enter/rename keys, sticky view settings, current-folder search, reliable transfers, and a UI that never hangs on a stalled network share.

## Tracking

Issues track the feature wishlist and design decisions. The three priorities above are labeled `priority:high`.

## This slice

Wayfinder is a sandboxed Mac App Store app: Swift and AppKit, macOS 14+. The stack, startup budget, FSEvents plan, and bookmark rules are in [docs/adr/0001-stack-and-permissions.md](docs/adr/0001-stack-and-permissions.md).

Back, Forward, Up, and Home stay in the toolbar. Side mouse buttons go Back and Forward. ⌥← / ⌥→ / ⌥↑ and ⌘[ / ⌘] / ⌘↑ do the same, and Settings can rebind those shortcuts. The path bar under the toolbar is clickable; ⌘L or ⌃L edits it, with `~` and Tab completion. A typed path outside a granted folder asks for Grant Folder Access. Home stays pinned at the top of the sidebar, and the toolbar Home button leaves a stalled or external location. Folders sort above files. View ▸ Remember This Folder's View keeps a folder's sort; otherwise the default applies everywhere. Those choices live in Wayfinder and follow a volume if it remounts. Nothing here writes `.DS_Store`. Settings ▸ Reset all folder views clears them.

Directory listing, icons, disk-space scans, and file operations (rename, duplicate, Trash, copy, and paste) run off the main thread. A stalled share or a pulled disk shows **This location is not responding** or **This disk was disconnected** in that window, with Retry and Leave This Location. Escape or Cancel stops a slow load. A long copy shows progress and can be cancelled; cancel removes the partial destination, leaves the source in place, dismisses the progress banner, and refreshes the listing. A name clash, a permission error, or a volume that disappeared is reported in the window. When the same share or disk comes back, Wayfinder reopens the last folder if it is still there.

The first time you open Home, choose **Grant access to your Home folder** and allow your real home folder (`/Users/<name>`, not the sandbox container). That one grant covers Desktop, Documents, and Downloads. Settings ▸ Folder Access lists grants, revokes them, and can grant another folder.

Return opens the selection. F2 renames in place, with the filename selected and the extension left alone. Settings can set Return to rename instead, and Settings ▸ Shortcuts can rebind Rename. Edit ▸ Rename and the context menu also start rename. ⌘F filters the current folder by name; Escape clears the filter. ⌘⇧N creates a folder, ⌘D duplicates, and ⌘⌫ moves the selection to the Trash. ⌘X cuts the selection and dims those items until you paste; ⌘C copies; ⌘V pastes (a cut is moved, a copy is copied); ⌘⌥V always moves. Escape cancels a pending cut. Drag onto a folder, the sidebar, or the breadcrumb to move; hold Option to copy. Name clashes ask Keep Both, Replace, or Stop.

## Build

Open `Wayfinder.xcodeproj`, or from the repository root:

```sh
xcodebuild test -project Wayfinder.xcodeproj -scheme Wayfinder -destination 'platform=macOS'
```

`Packages/WayfinderCore` is the Foundation library. `project.yml` describes the same targets for XcodeGen; the checked-in project is what CI builds. GitHub retired the `macos-14` runner. Pull requests and pushes to `main` run on the self-hosted Mac mini; a manual workflow run can still target `macos-15`. The deployment target stays macOS 14. See [docs/ci.md](docs/ci.md). After adding source files, `python3 scripts/generate_xcodeproj.py` rewrites that project. Debug builds are ad-hoc signed so this runs without a development team.

Release archives use Automatic signing with Team ID `4P2629648N`, Hardened Runtime, and the App Sandbox. Follow [docs/app-store-archive.md](docs/app-store-archive.md) to archive and export with `ExportOptions.plist` (`app-store-connect`). That path does not upload or submit. CI still builds Release ad hoc and fails if the signed entitlements contain anything beyond the three sandbox keys.

The App Store category is Productivity: Wayfinder is a file manager for everyday folders and documents. `ITSAppUsesNonExemptEncryption` is `NO`.
