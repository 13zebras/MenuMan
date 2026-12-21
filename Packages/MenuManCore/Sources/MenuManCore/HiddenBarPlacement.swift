import CoreGraphics

/// All coordinates are global, with the origin at the bottom left of the primary display.
public struct HiddenBarPlacement {
    public let bounds: CGRect

    public static func menuBarFrame(screen: CGRect, visibleFrame: CGRect) -> CGRect {
        let inset = screen.maxY - visibleFrame.maxY
        // Auto-hide can leave no inset. Reserve enough for a large menu bar, even with a notch.
        let height = inset > 0 ? inset : 50
        return CGRect(x: screen.minX, y: screen.maxY - height, width: screen.width, height: height)
    }

    public init(screen: CGRect, visibleFrame: CGRect, safeTop: CGFloat) {
        let bar = Self.menuBarFrame(screen: screen, visibleFrame: visibleFrame)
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
}
