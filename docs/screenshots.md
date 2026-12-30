# Screenshot mode

Screenshot mode is Debug only. Release builds ignore every flag on this page.

The capture Mac can stay at its current resolution. `--screenshot-out` renders the window at 2x backing scale and writes a PNG.

## Launch

From a Debug build of `Wayfinder.app`:

```sh
Wayfinder.app/Contents/MacOS/Wayfinder \
  --screenshot-demo \
  --screenshot-scene list \
  --screenshot-size 1280x800 \
  --screenshot-out /tmp/wayfinder-list.png
```

`--screenshot-demo` builds a fixture home with realistic names, types, dates, and sparse files so sizes read as megabytes and gigabytes without using that much disk. Nested folders give the Disk Space sunburst a richer tree. This fixture is separate from `--ui-testing`, so existing UI tests keep their own home.

The sidebar lists only demo volumes, **Macintosh HD** and **Travel SSD**. It does not list the host's mounted volumes. Settings ▸ Folder Access shows `/Users/alex`. Breadcrumb titles stay Home, Documents, and so on.

## Scenes

`--screenshot-scene` opens one of:

| Scene | What it shows |
| --- | --- |
| `list` | Documents ▸ Projects, a couple of levels deep, with one row selected |
| `sunburst` | Disk Space for Home |
| `path` | The path field editing `~/Doc` after Tab completion |
| `copy` | A frozen copy banner at about 60% |
| `settings` | Settings on the Shortcuts pane |
| `onboarding` | The first-run Home grant screen |

If the scene flag is omitted, `list` is used.

## Size and output

`--screenshot-size WxH` sets the window content size in points.

`--screenshot-out <path>` waits for the scene to settle, renders at 2x with `NSBitmapImageRep` and `cacheDisplay`, writes a PNG, and prints the final path. If the requested folder is not writable inside the sandbox, the file is written in the app's temporary directory and that path is printed instead.

`cacheDisplay` can miss toolbar items, the source-list material, or other window chrome that is not part of the content view. If a 2x offscreen capture of the toolbar or sidebar looks incomplete, treat that as a renderer limit and capture those regions another way.

## Flags that stay in Debug

`--ui-testing`, `--fresh-access`, `--keep-view-settings`, `--slow-chunk-copy`, `--slow-file-operations`, `--hang-file-operations`, `--file-operation-permission-denied`, and `--file-operation-volume-gone` also have no effect in Release.
