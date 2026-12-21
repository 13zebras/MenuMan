import AppKit

/// A key and its modifiers, for a shortcut that works in every app.
public struct Shortcut: Equatable, Sendable {
    /// As in `NSEvent.keyCode`: the key's place on the keyboard.
    public let keyCode: UInt16
    /// Only Control, Option, Shift, and Command.
    public let modifiers: NSEvent.ModifierFlags
    /// What the key types by itself, as it was when the user chose it.
    public let key: String

    private static let allowedModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    private static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19",
        90: "F20",
    ]
    private static let namedKeys: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌅", 117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    /// Not for the user to choose. It closes the hidden bar, and is taken from the other apps only while that is open.
    public static let escape = Shortcut(keyCode: 53, modifiers: [], key: "⎋")

    private init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// Nil for a key press that can't be a shortcut: one that would also type text, or a modifier key alone.
    ///
    /// - Parameter characters: What the key types without modifiers, from `NSEvent.characters(byApplyingModifiers:)`.
    public init?(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, characters: String?) {
        let modifiers = modifiers.intersection(Self.allowedModifiers)
        let isFunctionKey = Self.functionKeys[keyCode] != nil
        guard isFunctionKey || !modifiers.isDisjoint(with: [.control, .option, .command]),
              let key = Self.functionKeys[keyCode] ?? Self.namedKeys[keyCode]
              ?? characters.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }),
              !key.isEmpty else { return nil }
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// As menus show it, such as "⌃⌥B".
    public var description: String {
        let symbols: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + key
    }

    /// Whether both are the same key press. The label of the key can differ between two keyboard layouts.
    public func isSameKeyPress(as other: Shortcut?) -> Bool {
        keyCode == other?.keyCode && modifiers == other?.modifiers
    }

    /// For `UserDefaults`.
    var dictionary: [String: Any] {
        ["keyCode": Int(keyCode), "modifiers": Int(modifiers.rawValue), "key": key]
    }

    init?(dictionary: [String: Any]?) {
        guard let keyCode = (dictionary?["keyCode"] as? Int).flatMap(UInt16.init(exactly:)),
              let modifiers = (dictionary?["modifiers"] as? Int).flatMap(UInt.init(exactly:)),
              let key = dictionary?["key"] as? String else { return nil }
        self.init(keyCode: keyCode, modifiers: NSEvent.ModifierFlags(rawValue: modifiers), characters: key)
    }
}

/// For a settings file, with the modifiers by name.
extension Shortcut: Codable {
    private enum CodingKeys: String, CodingKey {
        case keyCode, modifiers, key
    }

    private static let modifierNames: [(NSEvent.ModifierFlags, String)] = [
        (.control, "control"), (.option, "option"), (.shift, "shift"), (.command, "command"),
    ]

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        let names = try file.decode([String].self, forKey: .modifiers)
        let modifiers = try names.map { name in
            guard let modifier = Self.modifierNames.first(where: { $0.1 == name })?.0 else {
                throw SettingsFileError("“\(name)” is no modifier key of a shortcut.")
            }
            return modifier
        }
        guard let shortcut = try Shortcut(
            keyCode: file.decode(UInt16.self, forKey: .keyCode), modifiers: NSEvent.ModifierFlags(modifiers),
            characters: file.decode(String.self, forKey: .key),
        ) else { throw SettingsFileError("A shortcut in the file can’t be used as a shortcut.") }
        self = shortcut
    }

    public func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: CodingKeys.self)
        try file.encode(keyCode, forKey: .keyCode)
        try file.encode(Self.modifierNames.filter { modifiers.contains($0.0) }.map(\.1), forKey: .modifiers)
        try file.encode(key, forKey: .key)
    }
}
