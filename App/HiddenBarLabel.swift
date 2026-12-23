import AppKit
import MenuManCore

/// The name of one icon of the row, in a small panel of its own just below the bar, like a tooltip. So the row is
/// only as tall as its icons. The panel takes no clicks and no keys.
final class HiddenBarLabel {
    private let panel = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true,
    )
    private let backdrop = HiddenBarBackdrop(cornerRadius: 7)
    private let text = NSTextField(labelWithString: "")

    init() {
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        backdrop.install(in: panel)
        text.font = .systemFont(ofSize: 12)
        text.lineBreakMode = .byTruncatingTail
        backdrop.view.addSubview(text)
    }

    /// - Parameter iconX: The middle of the icon, in the coordinates of the screens.
    func show(
        _ name: String, below bar: NSWindow, centeredAt iconX: CGFloat, placement: HiddenBarPlacement,
        look: HiddenBarLook,
    ) {
        text.stringValue = name
        text.sizeToFit()
        let padding = CGSize(width: 8, height: 5)
        let size = CGSize(width: text.frame.width + 2 * padding.width, height: text.frame.height + 2 * padding.height)
        guard let frame = placement.labelFrame(for: size, below: bar.frame, centeredAt: iconX) else { return hide() }
        panel.setFrame(frame, display: false)
        text.frame = NSRect(
            x: padding.width, y: padding.height, width: frame.width - 2 * padding.width, height: text.frame.height,
        )
        backdrop.show(look, in: panel)
        // A child goes where its parent goes: to the front, to another Space, and off the screen.
        if panel.parent !== bar { bar.addChildWindow(panel, ordered: .above) }
        backdrop.castShadow(of: panel)
    }

    func hide() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        backdrop.clear()
    }
}
