import Carbon
import Foundation
import Observation

public struct InputSource: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// What macOS knows about input sources. Tests use a made-up one.
@MainActor
public protocol InputSourceSystem {
    /// The sources that the user can switch to, in the order of macOS.
    var enabled: [InputSource] { get }
    var currentID: String? { get }
    func select(_ id: String) -> Bool
    /// Calls `onChange` when the list or the current source changes.
    func watch(onChange: @escaping @MainActor () -> Void)
}

/// The input sources for the Text Input entry. Views that read `list` and `currentID` follow their changes.
@MainActor
@Observable
public final class InputSources {
    public private(set) var list: [InputSource] = []
    public private(set) var currentID: String?
    @ObservationIgnored private let system: any InputSourceSystem

    public init(system: any InputSourceSystem) {
        self.system = system
        refresh()
        system.watch { [weak self] in self?.refresh() }
    }

    /// False if macOS refused, for example because the source was removed a moment ago.
    @discardableResult
    public func select(_ source: InputSource) -> Bool {
        let selected = system.select(source.id)
        refresh()
        return selected
    }

    private func refresh() {
        list = system.enabled
        currentID = system.currentID
    }
}

public final class SystemInputSources: NSObject, InputSourceSystem {
    private var onChange: (@MainActor () -> Void)?

    public var enabled: [InputSource] {
        // Leaves out the palettes (Emoji & Symbols, Keyboard Viewer), and input methods whose modes are listed instead.
        sources([
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: true,
        ]).compactMap { source in
            guard let id = Self.string(kTISPropertyInputSourceID, of: source) else { return nil }
            return InputSource(id: id, name: Self.string(kTISPropertyLocalizedName, of: source) ?? id)
        }
    }

    public var currentID: String? {
        Self.string(kTISPropertyInputSourceID, of: TISCopyCurrentKeyboardInputSource().takeRetainedValue())
    }

    public func select(_ id: String) -> Bool {
        guard let source = sources([kTISPropertyInputSourceID: id]).first else { return false }
        return TISSelectInputSource(source) == noErr
    }

    public func watch(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        for name in [kTISNotifyEnabledKeyboardInputSourcesChanged, kTISNotifySelectedKeyboardInputSourceChanged] {
            // MenuMan is rarely the active app, and AppKit holds back other distributed notifications until it is.
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(changed), name: Notification.Name(name! as String), object: nil,
                suspensionBehavior: .deliverImmediately,
            )
        }
    }

    @objc private func changed() {
        onChange?()
    }

    private func sources(_ filter: [CFString: Any]) -> [TISInputSource] {
        TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func string(_ key: CFString, of source: TISInputSource) -> String? {
        guard let value = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
    }
}
