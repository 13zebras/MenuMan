import Foundation

/// The space between the icons of the horizontal row, in whole points.
public struct HiddenBarSpacing: Equatable, Sendable {
    public static let range = 4.0 ... 24.0
    /// What versions before the slider saved, and wrote to a settings file.
    private static let named = ["small": 4.0, "medium": 8.0, "large": 16.0]

    public var points: Double {
        didSet { points = Self.inRange(points) }
    }

    public init(_ points: Double = 8) {
        self.points = Self.inRange(points)
    }

    /// A saved value: points, or an old name. A launch argument gives the points as text.
    init?(saved: Any?) {
        if let name = saved as? String, let points = Self.named[name] ?? Double(name) {
            self.init(points)
        } else if let points = saved as? Double {
            self.init(points)
        } else {
            return nil
        }
    }

    /// A damaged saved value can be "NaN", which no range holds, and which can't become a whole number.
    private static func inRange(_ points: Double) -> Double {
        points.isFinite ? min(max(points.rounded(), range.lowerBound), range.upperBound) : 8
    }
}

/// For a settings file. Unlike saved values, values that make no sense are an error here.
extension HiddenBarSpacing: Codable {
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        let points: Double? =
            if let name = try? value.decode(String.self) { Self.named[name] } else { try value.decode(Double.self) }
        guard let points, Self.range.contains(points), points == points.rounded() else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "")
        }
        self.init(points)
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(Int(points))
    }
}

/// An sRGB colour, written as "#RRGGBB" in the saved settings and in a settings file.
public struct BarColor: Equatable, Sendable {
    /// 0xRRGGBB.
    let rgb: UInt32

    init(rgb: UInt32) {
        self.rgb = rgb
    }

    /// Each from 0 to 1.
    public init(red: Double, green: Double, blue: Double) {
        rgb = [red, green, blue].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }

    public init?(hex: String) {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit),
              let rgb = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.rgb = rgb
    }

    public var hex: String { String(format: "#%06X", rgb) }
    public var red: Double { Double(rgb >> 16 & 0xFF) / 255 }
    public var green: Double { Double(rgb >> 8 & 0xFF) / 255 }
    public var blue: Double { Double(rgb & 0xFF) / 255 }

    /// Whether light text has more contrast than dark text on this colour, by the WCAG formula. A see-through colour
    /// is judged over a typical dark or light desktop, since MenuMan can't see the real one.
    public func needsLightText(opacity: Double, overDarkDesktop: Bool) -> Bool {
        let desktop = overDarkDesktop ? [20.0, 24, 52] : [205.0, 222, 236]
        let seen = zip([red, green, blue], desktop).map { $0 * opacity + $1 / 255 * (1 - opacity) }
        func contrast(withText text: Double, at textOpacity: Double) -> Double {
            let luminances = [seen.map { text * textOpacity + $0 * (1 - textOpacity) }, seen].map { color in
                let linear = color.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
                return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
            }
            return (max(luminances[0], luminances[1]) + 0.05) / (min(luminances[0], luminances[1]) + 0.05)
        }
        return contrast(withText: 1, at: 0.93) >= contrast(withText: 0, at: 0.88)
    }
}

extension BarColor: Codable {
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        guard let color = try Self(hex: value.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "")
        }
        self = color
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(hex)
    }
}

/// The background and the border of MenuMan's own hidden bar. Nothing here styles the menu bar.
public struct HiddenBarLook: Equatable, Sendable {
    public enum Background: String, Codable, Sendable {
        /// The material of a macOS menu.
        case system
        case glass, darkGlass, custom
    }

    public enum Border: String, Codable, Sendable {
        case hairline, strong, custom, none
    }

    public static let opacityRange = 0.1 ... 1.0

    public var background = Background.system
    /// Only `Background.custom` uses the colour and its opacity.
    public var backgroundColor = BarColor(rgb: 0x1D3557)
    public var backgroundOpacity = 0.7 {
        didSet { backgroundOpacity = Self.inRange(backgroundOpacity) }
    }

    public var border = Border.hairline
    /// Only `Border.custom` uses it.
    public var borderColor = BarColor(rgb: 0xFFB000)

    public init() {}

    /// Whether the bar is dark, with light text.
    public func isDark(inDarkMode: Bool) -> Bool {
        switch background {
        case .system, .glass: inDarkMode
        case .darkGlass: true
        case .custom: backgroundColor.needsLightText(opacity: backgroundOpacity, overDarkDesktop: inDarkMode)
        }
    }

    private static func inRange(_ opacity: Double) -> Double {
        opacity.isFinite ? min(max(opacity, opacityRange.lowerBound), opacityRange.upperBound) : 0.7
    }

    /// For `UserDefaults`.
    var dictionary: [String: Any] {
        [
            "background": background.rawValue, "backgroundColor": backgroundColor.hex,
            "backgroundOpacity": backgroundOpacity, "border": border.rawValue, "borderColor": borderColor.hex,
        ]
    }

    /// A saved value that makes no sense becomes the first setting.
    init(dictionary: [String: Any]?) {
        func value<Value>(_ key: String, _ make: (String) -> Value?) -> Value? {
            (dictionary?[key] as? String).flatMap(make)
        }
        background = value("background", Background.init) ?? background
        backgroundColor = value("backgroundColor", BarColor.init(hex:)) ?? backgroundColor
        backgroundOpacity = Self.inRange(dictionary?["backgroundOpacity"] as? Double ?? backgroundOpacity)
        border = value("border", Border.init) ?? border
        borderColor = value("borderColor", BarColor.init(hex:)) ?? borderColor
    }
}

/// For a settings file. A file without one of them gives its first setting.
extension HiddenBarLook: Codable {
    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        background = try file.decodeIfPresent(Background.self, forKey: .background) ?? background
        backgroundColor = try file.decodeIfPresent(BarColor.self, forKey: .backgroundColor) ?? backgroundColor
        let opacity = try file.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? backgroundOpacity
        guard Self.opacityRange.contains(opacity) else {
            throw SettingsFileError("“backgroundOpacity” must be from 0.1 to 1.")
        }
        backgroundOpacity = opacity
        border = try file.decodeIfPresent(Border.self, forKey: .border) ?? border
        borderColor = try file.decodeIfPresent(BarColor.self, forKey: .borderColor) ?? borderColor
    }
}
