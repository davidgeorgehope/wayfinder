# Mac App Store archive

This is the archive and export path for a Mac App Store build. It does not upload, submit, or change App Store Connect.

## Signing

| Configuration | Signing | Hardened Runtime | Entitlements |
| --- | --- | --- | --- |
| Debug (including CI `xcodebuild test`) | Manual, ad hoc (`-`) | Off | `WayfinderApp/WayfinderApp.entitlements` |
| Release archive | Automatic, team `TEAMIDPLACEHOLDER` until you replace it | On | Same three sandbox keys |

Replace `TEAMIDPLACEHOLDER` with your 10-character Apple Developer Team ID in three places before you archive:

1. `DEVELOPMENT_TEAM` on the Release configuration (`project.yml` and the checked-in Xcode project).
2. `teamID` in [`ExportOptions.plist`](../ExportOptions.plist).
3. Xcode's Signing & Capabilities pane, if you archive from the IDE.

CI keeps building unsigned/ad hoc. The workflow overrides Release signing back to Manual / `-` so the macos-15 runner does not need a development team, then checks that the signed Release app contains only:

- `com.apple.security.app-sandbox`
- `com.apple.security.files.user-selected.read-write`
- `com.apple.security.files.bookmarks.app-scope`

There are no temporary-exception entitlements and no `network.server` entitlement in Debug or Release.

## Version numbers

- `MARKETING_VERSION` (`CFBundleShortVersionString`) is the App Store version, currently `0.1.0`.
- `CURRENT_PROJECT_VERSION` (`CFBundleVersion`) is the build number, currently `1`. Raise the build number for every upload. Raise the marketing version when the App Store listing version changes.

## Archive

From the repository root, after the Team ID is set:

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
- `PrivacyInfo.xcprivacy` declares UserDefaults (`CA92.1`) and file-timestamp APIs (`DDA9.1`, `C617.1`, `3B52.1`). Disk-space required-reason APIs (`statfs`, volume capacity keys, and similar) are not used. The sunburst view sums file allocated sizes.

## First launch

If Home is not covered by a saved security-scoped bookmark, the window shows **Grant access to your Home folder**. That button opens the Open panel at the real `/Users/<name>` home, not the sandbox container. Settings ▸ Folder Access lists grants, can revoke them, and can grant another folder.
