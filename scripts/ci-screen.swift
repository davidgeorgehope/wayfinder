// Makes a small GitHub-hosted display large enough for Wayfinder's 1040-wide
// window. No-ops when the screen is already big enough, and leaves the current
// mode alone when a larger one cannot be selected.
import CoreGraphics
import Foundation

let display = CGMainDisplayID()
let bounds = CGDisplayBounds(display)
print("current \(bounds.width)x\(bounds.height) points, \(CGDisplayPixelsWide(display))x\(CGDisplayPixelsHigh(display)) pixels")

if bounds.width >= 1440, bounds.height >= 900 {
    print("screen already large enough")
    exit(0)
}

let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
guard let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] else {
    print("no display modes; leaving the screen unchanged")
    exit(0)
}

for mode in modes {
    let usable = CGDisplayModeIsUsableForDesktopGUI(mode)
    print("mode \(mode.width)x\(mode.height) pixels \(mode.pixelWidth)x\(mode.pixelHeight) usable \(usable)")
}

let candidates = modes.filter { mode in
    CGDisplayModeIsUsableForDesktopGUI(mode) && mode.width >= 1440 && mode.height >= 900
}
guard let chosen = candidates.min(by: { ($0.width * $0.height) < ($1.width * $1.height) }) else {
    print("no larger desktop mode; leaving the screen unchanged")
    exit(0)
}

var config: CGDisplayConfigRef?
guard CGBeginDisplayConfiguration(&config).rawValue == 0 else {
    print("could not begin display configuration")
    exit(0)
}
if CGConfigureDisplayWithDisplayMode(config, display, chosen, nil).rawValue != 0 {
    CGCancelDisplayConfiguration(config)
    print("could not select \(chosen.width)x\(chosen.height)")
    exit(0)
}
let completed = CGCompleteDisplayConfiguration(config, .forSession)
let updated = CGDisplayBounds(display)
print("set \(chosen.width)x\(chosen.height) complete \(completed.rawValue), now \(updated.width)x\(updated.height)")
