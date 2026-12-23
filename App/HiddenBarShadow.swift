import AppKit

/// The shadow of one of MenuMan's panels, in a panel of its own below it. The system's shadow draws a light rim on
/// the edge of its panel, which is a border that Border: None must not have. The panel takes no clicks.
final class HiddenBarShadow {
    /// Room for the blur of the largest shadow, and its offset.
    private static let margin: CGFloat = 40

    private let panel = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true,
    )
    private let shadow = CALayer()
    private let hole = CAShapeLayer()

    init() {
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // VoiceOver would list it as an empty window.
        panel.setAccessibilityElement(false)
        let view = NSView()
        view.wantsLayer = true
        panel.contentView = view
        shadow.shadowOpacity = 0.3
        view.layer?.addSublayer(shadow)
        // A see-through background must not show its own shadow.
        hole.fillRule = .evenOdd
        view.layer?.mask = hole
    }

    /// - Parameter cornerRadius: Of the owner's shape. A small shape gets a small shadow.
    func show(around owner: NSWindow, cornerRadius: CGFloat) {
        let frame = owner.frame.insetBy(dx: -Self.margin, dy: -Self.margin)
        panel.setFrame(frame, display: false)
        let bounds = CGRect(origin: .zero, size: frame.size)
        let shape = CGPath(
            roundedRect: bounds.insetBy(dx: Self.margin, dy: Self.margin), cornerWidth: cornerRadius,
            cornerHeight: cornerRadius, transform: nil,
        )
        let around = CGMutablePath()
        around.addRect(bounds)
        around.addPath(shape)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadow.shadowPath = shape
        shadow.shadowRadius = cornerRadius
        shadow.shadowOffset = CGSize(width: 0, height: -cornerRadius / 2)
        hole.frame = bounds
        hole.path = around
        CATransaction.commit()
        // A child goes where its owner goes: to the front, to another Space, and off the screen.
        if panel.parent !== owner { owner.addChildWindow(panel, ordered: .below) }
    }

    func hide() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }
}
