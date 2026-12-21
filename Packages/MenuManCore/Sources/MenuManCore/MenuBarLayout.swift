import ApplicationServices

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

    /// Nil if the frame, the list of icons, or one icon couldn't be read.
    public init?(read frame: CGRect?, icons: [CGRect?]?, notch: CGRect?) {
        guard let frame, let icons = icons.flatMap(Self.complete) else { return nil }
        self.init(frame: frame, icons: icons, notch: notch)
    }

    /// macOS gives a click this close to a menu or an icon to that menu or icon. One point was measured.
    static let margin: CGFloat = 4

    /// The menu bar in which the point is on the empty part, between the last menu and the first icon.
    ///
    /// Nil if the layout isn't known for certain, so that no click on a menu or an icon is taken for one.
    ///
    /// - Parameters:
    ///   - bars: Nil, also for one bar, if it couldn't be read.
    ///   - menus: The front app's menus, with the Apple menu. Accessibility reports them for one screen. Nil, also
    ///     for one menu, if it couldn't be read.
    public static func emptyBar(at point: CGPoint, bars: [MenuBarLayout?]?, menus: [CGRect?]?) -> MenuBarLayout? {
        guard let bars = bars.flatMap(complete), let menus = menus.flatMap(complete)?.filter({ !$0.isEmpty }),
              let bar = bars.first(where: { $0.frame.contains(point) }),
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

    /// Whether no MenuBarAgent finds an icon at a place.
    ///
    /// - Parameter hits: From each MenuBarAgent, the status of its hit test, and the role of what it found.
    public static func isEmpty(hits: [(status: AXError, role: String?)]) -> Bool {
        // On macOS 27.3, MenuBarAgent answers "not implemented" where it has no icon. Every other failure, such as
        // a timeout, is no answer.
        !hits.isEmpty && hits.allSatisfy {
            $0.status == .success ? $0.role == kAXWindowRole : [.notImplemented, .noValue].contains($0.status)
        }
    }

    /// Nil if one part is missing. The gap would grow over a menu or an icon that is left out.
    private static func complete<Part>(_ parts: [Part?]) -> [Part]? {
        let read = parts.compactMap(\.self)
        return read.count == parts.count ? read : nil
    }
}
