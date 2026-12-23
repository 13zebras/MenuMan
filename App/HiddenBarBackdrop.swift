import AppKit
import MenuManCore

/// The background and the border of the hidden bar. They style MenuMan's own panels only, never the menu bar.
final class HiddenBarBackdrop {
    private let cornerRadius: CGFloat

    /// The panel's content view. The entries of the bar lie over the background.
    let view = NSView()
    /// Nil until the bar opens, and after it closes, so that each opening reads the Mac's appearance.
    private var shown: (background: NSView, look: HiddenBarLook)?

    private let shadow = HiddenBarShadow()

    var look: HiddenBarLook? { shown?.look }

    init(cornerRadius: CGFloat = 12) {
        self.cornerRadius = cornerRadius
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
    }

    /// Makes `view` all that the panel shows.
    func install(in panel: NSPanel) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The system's shadow has a light rim, which no setting takes away. `castShadow` draws one without it.
        panel.hasShadow = false
        panel.contentView = view
    }

    /// After the panel has its place and its size.
    func castShadow(of panel: NSPanel) {
        shadow.show(around: panel, cornerRadius: cornerRadius)
    }

    func show(_ look: HiddenBarLook, in panel: NSPanel) {
        guard look != shown?.look else { return }
        shown?.background.removeFromSuperview()
        let inDarkMode = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let isDark = look.isDark(inDarkMode: inDarkMode)
        // Dark glass and a custom colour don't follow the Mac's appearance, so the text follows them.
        panel.appearance = look.background == .system || look.background == .glass
            ? nil : NSAppearance(named: isDark ? .darkAqua : .aqua)

        let background: NSView
        switch look.background {
        case .system:
            let blur = NSVisualEffectView()
            blur.material = .menu
            blur.state = .active
            background = blur
        case .glass, .darkGlass, .custom:
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            // Without the shade, the two kinds of glass are the same in dark mode. A black tint makes the glass grey.
            var color = look.background == .darkGlass ? CGColor(gray: 0, alpha: 0.4) : nil
            if look.background == .custom {
                // Clear glass shows the most of what is behind a colour that is nearly clear, and its blur keeps the
                // names readable. The material of a menu hides nearly all of it.
                glass.style = .clear
                color = Self.color(look.backgroundColor, alpha: look.backgroundOpacity)
            }
            if let color {
                let fill = NSView()
                fill.wantsLayer = true
                fill.layer?.backgroundColor = color
                glass.contentView = fill
            }
            background = glass
        }
        background.frame = view.bounds
        background.autoresizingMask = [.width, .height]
        view.addSubview(background, positioned: .below, relativeTo: nil)
        shown = (background, look)

        let line: CGFloat = isDark ? 1 : 0
        // hsl(240 6% 29%): what a faint white line gives on the material of a menu, here on every background.
        let hairline = isDark ? CGColor(srgbRed: 0.2726, green: 0.2726, blue: 0.3074, alpha: 1)
            : CGColor(gray: 0, alpha: 0.14)
        view.layer?.borderWidth = look.border == .none ? 0 : 1
        view.layer?.borderColor = switch look.border {
        case .hairline: hairline
        case .strong: CGColor(gray: line, alpha: isDark ? 0.48 : 0.42)
        case .custom: Self.color(look.borderColor, alpha: 1)
        case .none: nil
        }
    }

    func clear() {
        shadow.hide()
        shown?.background.removeFromSuperview()
        shown = nil
    }

    private static func color(_ color: BarColor, alpha: Double) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}
