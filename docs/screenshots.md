# Screenshot mode

Screenshot mode is Debug only. Release builds ignore every flag on this page.

The capture display is 1920×1080 at 1x. Do not change that resolution. Capture the real window with `screencapture`; do not use an offscreen 2x render.

## Launch

From a Debug build of `Wayfinder.app`:

```sh
Wayfinder.app/Contents/MacOS/Wayfinder \
  --screenshot-demo \
  --screenshot-scene list \
  --screenshot-size 1280x800
```

`--screenshot-demo` builds a fixture home with realistic names, types, dates, and sparse files so sizes read as megabytes and gigabytes without using that much disk. The Disk Space scan uses logical size in this mode so those sparse files still fill the chart. Nested folders give the sunburst many wedges. This fixture is separate from `--ui-testing`, so existing UI tests keep their own home.

The sidebar lists only demo volumes, **Macintosh HD** and **Travel SSD**. It does not list the host's mounted volumes. Settings ▸ Folder Access shows `/Users/alex`. Displayed paths use `/Users/alex/...`, and the sunburst root is named Home.

## Scenes

`--screenshot-scene` opens one of:

| Scene | What it shows |
| --- | --- |
| `list` | Documents ▸ Projects with a full listing and one row selected. Back is enabled. |
| `sunburst` | Disk Space for Home |
| `path` | Downloads, with the path field completing `~/Pictures/Trips/` |
| `copy` | Movies, with a frozen copy banner for `Incoming.mov` at about 60% |
| `settings` | Settings on the Shortcuts pane, with the list window showing Documents ▸ Projects |
| `onboarding` | The first-run Home grant screen |

If the scene flag is omitted, `list` is used.

## Size and capture

`--screenshot-size WxH` sets the window content size in points.

After the scene is on screen, capture the real window:

```sh
screencapture -o -l "$(osascript -e 'tell application "System Events" to get id of window 1 of process "Wayfinder"')" /tmp/wayfinder-list.png
```

`screencapture -l` needs the window number. If the AppleScript lookup is unavailable, use the number from Accessibility Inspector or `CGWindowListCopyWindowInfo`.

## Flags that stay in Debug

`--ui-testing`, `--fresh-access`, `--keep-view-settings`, `--slow-chunk-copy`, `--slow-file-operations`, `--hang-file-operations`, `--file-operation-permission-denied`, and `--file-operation-volume-gone` also have no effect in Release.
