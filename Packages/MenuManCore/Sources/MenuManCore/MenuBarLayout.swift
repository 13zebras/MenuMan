import CoreGraphics

/// One screen's menu bar. All frames are global, with the origin at the top left, as Accessibility gives them.
public struct MenuBarLayout: Equatable, Sendable {
    public let frame: CGRect
    /// Every icon on the right, also those of macOS.
    public let icons: [CGRect]
    /// The camera housing of a MacBook's screen.
    public let notch: CGRect?

    public init(frame: CGRect, icons: [CGRect], notch: CGRect?) {
        self.frame = frame
        self.icons = icons
        self.notch = notch
    }

    /// macOS gives a click this close to a menu or an icon to that menu or icon. One point was measured.
    static let margin: CGFloat = 4

    /// The menu bar in which the point is on the empty part, between the last menu and the first icon.
    ///
    /// Nil if the layout isn't known for certain, so that no click on a menu or an icon is taken for one.
    ///
    /// - Parameter menus: The front app's menus, with the Apple menu. Accessibility reports them for one screen.
    public static func emptyBar(at point: CGPoint, bars: [MenuBarLayout], menus: [CGRect]) -> MenuBarLayout? {
        let menus = menus.filter { !$0.isEmpty }
        guard let bar = bars.first(where: { $0.frame.contains(point) }),
              let menusBar = bars.first(where: { bar in menus.contains { $0.intersects(bar.frame) } }),
              let lastMenu = menus.map(\.maxX).max(), let firstIcon = bar.icons.map(\.minX).min() else { return nil }
        // Every screen shows the menus at the same distance from its left edge.
        let menusEnd = bar.frame.minX + lastMenu - menusBar.frame.minX
        if let notch = bar.notch {
            // Menus that reach the notch go on after it, and only their own screen reports where.
            if menusBar != bar, menusEnd + margin > notch.minX { return nil }
            if point.x > notch.minX - margin, point.x < notch.maxX + margin { return nil }
        }
        return point.x > menusEnd + margin && point.x < firstIcon - margin ? bar : nil
    }
}
