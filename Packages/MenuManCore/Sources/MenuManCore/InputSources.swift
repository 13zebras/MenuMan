import Carbon
import Foundation

public struct InputSource: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
}

/// The input sources of macOS, read anew at each call. Text Input Sources works only on the main thread.
@MainActor
public enum InputSources {
    /// The sources that the user can switch to, in the order of macOS.
    public static var enabled: [InputSource] {
        // Leaves out the palettes (Emoji & Symbols, Keyboard Viewer), and input methods whose modes are listed instead.
        sources([
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: true,
        ]).compactMap { source in
            guard let id = string(kTISPropertyInputSourceID, of: source) else { return nil }
            return InputSource(id: id, name: string(kTISPropertyLocalizedName, of: source) ?? id)
        }
    }

    public static var currentID: String? {
        string(kTISPropertyInputSourceID, of: TISCopyCurrentKeyboardInputSource().takeRetainedValue())
    }

    /// False if macOS refused, for example because the source was removed a moment ago.
    public static func select(_ id: String) -> Bool {
        guard let source = sources([kTISPropertyInputSourceID: id]).first else { return false }
        return TISSelectInputSource(source) == noErr
    }

    private static func sources(_ filter: [CFString: Any]) -> [TISInputSource] {
        TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func string(_ key: CFString, of source: TISInputSource) -> String? {
        guard let value = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }
}
