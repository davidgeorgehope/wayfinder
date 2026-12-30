# Mac App Store archive

This is the archive and export path for a Mac App Store build. It does not upload, submit, or change App Store Connect.

## Signing

| Configuration | Signing | Hardened Runtime | Entitlements |
| --- | --- | --- | --- |
| Debug (including CI `xcodebuild test`) | Manual, ad hoc (`-`) | Off | `WayfinderApp/WayfinderApp.entitlements` |
| Release archive | Automatic, team `4P2629648N` | On | Same three sandbox keys |

The Release Team ID is `4P2629648N` in `DEVELOPMENT_TEAM` (`project.yml` and the checked-in Xcode project) and in `teamID` in [`ExportOptions.plist`](../ExportOptions.plist).

CI keeps building unsigned/ad hoc. The workflow overrides Release signing back to Manual / `-` and `DEVELOPMENT_TEAM=""` so the CI runner does not need a development team, then checks that the signed Release app contains only:

- `com.apple.security.app-sandbox`
- `com.apple.security.files.user-selected.read-write`
- `com.apple.security.files.bookmarks.app-scope`

There are no temporary-exception entitlements and no `network.server` entitlement in Debug or Release.

## Version numbers

- `MARKETING_VERSION` (`CFBundleShortVersionString`) is the App Store version, currently `1.0`.
- `CURRENT_PROJECT_VERSION` (`CFBundleVersion`) is the build number, currently `2`. Raise the build number for every upload. Raise the marketing version when the App Store listing version changes.

## Archive

From the repository root:

```sh
xcodebuild archive \
  -project Wayfinder.xcodeproj \
  -scheme Wayfinder \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath build/Wayfinder.xcarchive
```

In Xcode: Product ▸ Archive, with the Wayfinder scheme and the Release configuration.

The Release build is sandboxed and uses Hardened Runtime. Do not add Full Disk Access, temporary-exception paths, or network server entitlements.

## Export

[`ExportOptions.plist`](../ExportOptions.plist) uses the `app-store-connect` method and writes a local package. `destination` is `export`, so this step does not upload.

```sh
xcodebuild -exportArchive \
  -archivePath build/Wayfinder.xcarchive \
  -exportPath build/export \
  -exportOptionsPlist ExportOptions.plist
```

The export produces a `.pkg` under `build/export`. Stop there. Uploading, TestFlight, and App Review submission are out of scope for this repository step.

## Category, encryption, privacy

- Category is **Productivity** (`public.app-category.productivity`). Wayfinder is a general file manager for documents, folders, and disk-space review, not a compiler or IDE.
- `ITSAppUsesNonExemptEncryption` is `NO`. The app does not implement custom encryption.
- `PrivacyInfo.xcprivacy` declares UserDefaults (`CA92.1`) and file-timestamp APIs (`DDA9.1`, `C617.1`, `3B52.1`). A v1 re-audit found the same required-reason APIs: `UserDefaults` for view settings and shortcuts; `contentModificationDate`, `attributesOfItem` modification dates, and `setAttributes` when copying timestamps or stamping the Debug screenshot fixture. Disk-space required-reason APIs (`statfs`, `statvfs`, volume capacity keys, `systemFreeSize`) are not used. The sunburst view sums file allocated sizes from `getattrlistbulk` and URL resource values. System boot time APIs (`systemUptime`, `mach_absolute_time`) are not used.

## First launch

If Home is not covered by a saved security-scoped bookmark, the window shows **Grant access to your Home folder**. That button opens the Open panel at the real `/Users/<name>` home, not the sandbox container. Settings ▸ Folder Access lists grants, can revoke them, and can grant another folder.
