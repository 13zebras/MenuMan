import AppKit
import MenuManCore

extension NSScreen {
    /// With "Displays have separate Spaces" off, macOS shows the menu bar on the first screen only.
    var hasMenuBar: Bool { NSScreen.screensHaveSeparateSpaces || self == NSScreen.screens.first }

    var menuBarFrame: NSRect {
        HiddenBarPlacement.menuBarFrame(screen: frame, visibleFrame: visibleFrame, hasMenuBar: hasMenuBar)
    }

    /// The screen whose menu bar holds the point. The origin is at the bottom left, as for `NSEvent.mouseLocation`.
    static func withMenuBar(at point: NSPoint) -> NSScreen? {
        screens.first { NSMouseInRect(point, $0.menuBarFrame, false) }
    }
}
