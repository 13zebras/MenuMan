import AppKit

/// The styles of MenuMan's own icon. To add one, add a case here, and its symbol below.
public enum MenuBarIcon: String, CaseIterable, Sendable {
    case chevron, dot, ellipsis

    /// Drawn on the icon's top right corner.
    public enum Mark: CaseIterable, Sendable {
        case newApps, missingPermission
    }

    public var name: String { rawValue.capitalized }

    public var symbolName: String {
        switch self {
        case .chevron: "chevron.down"
        case .dot: "circlebadge.fill"
        case .ellipsis: "ellipsis"
        }
    }

    /// A template image, so that macOS colours it for light and dark menu bars. Its size is the same with and without a
    /// mark, so that the icons next to it stay in place.
    public func image(mark: Mark?, showingEverything: Bool = false) -> NSImage {
        let icon = Self.symbol(showingEverything ? "eye.fill" : symbolName, size: 15)
        let badge = mark.map {
            switch $0 {
            case .newApps: Self.symbol("circle.fill", size: 5)
            case .missingPermission: Self.symbol("exclamationmark.triangle.fill", size: 8)
            }
        }
        let image = NSImage(size: NSSize(width: 27, height: 22), flipped: false) { canvas in
            icon.draw(in: NSRect(
                x: canvas.midX - icon.size.width / 2, y: canvas.midY - icon.size.height / 2,
                width: icon.size.width, height: icon.size.height,
            ))
            guard let badge else { return true }
            let corner = NSRect(
                x: canvas.maxX - badge.size.width, y: canvas.maxY - badge.size.height,
                width: badge.size.width, height: badge.size.height,
            )
            // A gap around the mark keeps it apart from the icon.
            badge.draw(in: corner.insetBy(dx: -1, dy: -1), from: .zero, operation: .destinationOut, fraction: 1)
            badge.draw(in: corner)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func symbol(_ name: String, size: CGFloat) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium)) ?? NSImage()
    }
}
