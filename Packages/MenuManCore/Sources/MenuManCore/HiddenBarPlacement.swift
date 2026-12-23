import CoreGraphics

/// All coordinates are global, with the origin at the bottom left of the primary display.
public struct HiddenBarPlacement {
    public let bounds: CGRect

    /// - Parameter hasMenuBar: False for a screen on which macOS shows no menu bar. Its frame is then empty.
    public static func menuBarFrame(screen: CGRect, visibleFrame: CGRect, hasMenuBar: Bool) -> CGRect {
        let inset = screen.maxY - visibleFrame.maxY
        // Auto-hide can leave no inset. Reserve enough for a large menu bar, even with a notch.
        let height = !hasMenuBar ? 0 : inset > 0 ? inset : 50
        return CGRect(x: screen.minX, y: screen.maxY - height, width: screen.width, height: height)
    }

    public init(screen: CGRect, visibleFrame: CGRect, safeTop: CGFloat, hasMenuBar: Bool) {
        let bar = Self.menuBarFrame(screen: screen, visibleFrame: visibleFrame, hasMenuBar: hasMenuBar)
        let top = min(screen.maxY - safeTop, bar.minY)
        let usable = CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: top - screen.minY)
        bounds = usable.intersection(visibleFrame).insetBy(dx: 6, dy: 6)
    }

    public func frame(for size: CGSize, centeredAt anchorX: CGFloat) -> CGRect {
        let width = min(size.width.rounded(.up), bounds.width)
        let height = min(size.height.rounded(.up), bounds.height)
        let left = min(max((anchorX - width / 2).rounded(), bounds.minX), bounds.maxX - width)
        return CGRect(x: left, y: bounds.maxY - height, width: width, height: height)
    }

    /// Where the name of a row's icon goes: just below the bar, centred under the icon, and never past the edge of
    /// the screen. Nil for an icon that is scrolled out of the bar: its name would sit under another icon.
    public func labelFrame(for size: CGSize, below bar: CGRect, centeredAt iconX: CGFloat) -> CGRect? {
        guard bar.minX ... bar.maxX ~= iconX else { return nil }
        var frame = frame(for: size, centeredAt: iconX)
        frame.origin.y = bar.minY - 4 - frame.height
        return frame
    }
}
