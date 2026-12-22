import AppKit
import MenuManCore

/// The background and the border of the hidden bar. They style MenuMan's own panel only, never the menu bar.
final class HiddenBarBackdrop {
    private static let cornerRadius: CGFloat = 12

    /// The panel's content view. The entries of the bar lie over the background.
    let view = NSView()
    /// Nil until the bar opens, and after it closes, so that each opening reads the Mac's appearance.
    private var shown: (background: NSView, look: HiddenBarLook)?

    init() {
        view.wantsLayer = true
        view.layer?.cornerRadius = Self.cornerRadius
        view.layer?.masksToBounds = true
    }

    func show(_ look: HiddenBarLook, in panel: NSPanel) {
        guard look != shown?.look else { return }
        clear()
        let inDarkMode = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let isDark = look.isDark(inDarkMode: inDarkMode)
        // Dark glass and a custom colour don't follow the Mac's appearance, so the text follows them.
        panel.appearance = look.background == .system || look.background == .glass
            ? nil : NSAppearance(named: isDark ? .darkAqua : .aqua)

        let background: NSView
        switch look.background {
        case .system:
            background = Self.blur()
        case .glass, .darkGlass:
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.cornerRadius
            // Without the shade, the two kinds of glass are the same in dark mode. A black tint makes the glass grey.
            if look.background == .darkGlass {
                let shade = NSView()
                shade.wantsLayer = true
                shade.layer?.backgroundColor = CGColor(gray: 0, alpha: 0.4)
                glass.contentView = shade
            }
            background = glass
        case .custom:
            // The blur keeps the names readable through a colour that is nearly clear.
            background = Self.blur()
            let fill = NSView(frame: background.bounds)
            fill.autoresizingMask = [.width, .height]
            fill.wantsLayer = true
            fill.layer?.backgroundColor = Self.color(look.backgroundColor, alpha: look.backgroundOpacity)
            background.addSubview(fill)
        }
        background.frame = view.bounds
        background.autoresizingMask = [.width, .height]
        view.addSubview(background, positioned: .below, relativeTo: nil)
        shown = (background, look)

        let line: CGFloat = isDark ? 1 : 0
        view.layer?.borderWidth = look.border == .none ? 0 : 1
        view.layer?.borderColor = switch look.border {
        case .hairline: CGColor(gray: line, alpha: isDark ? 0.16 : 0.14)
        case .strong: CGColor(gray: line, alpha: isDark ? 0.48 : 0.42)
        case .custom: Self.color(look.borderColor, alpha: 1)
        case .none: nil
        }
    }

    func clear() {
        shown?.background.removeFromSuperview()
        shown = nil
    }

    private static func blur() -> NSVisualEffectView {
        let blur = NSVisualEffectView()
        blur.material = .menu
        blur.state = .active
        return blur
    }

    private static func color(_ color: BarColor, alpha: Double) -> CGColor {
        CGColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: alpha)
    }
}
