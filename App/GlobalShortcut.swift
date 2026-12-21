import AppKit
import Carbon.HIToolbox
import MenuManCore
import Observation

/// A shortcut that works while another app is in front, also in full screen. Carbon's hot keys need no permission.
@Observable
final class GlobalShortcut {
    /// The shortcut that couldn't be set: another app has it, or another shortcut of MenuMan is the same.
    private(set) var refused: Shortcut?

    /// While this is true, no shortcut works, and the keys reach the recorder in Settings.
    static var isSuspended = false {
        didSet {
            for one in all.values {
                let isSet = one.register()
                // A warning about another shortcut, which was refused in place of this one, stays.
                if !isSuspended, !isSet || one.refused == one.shortcut { one.refused = isSet ? nil : one.shortcut }
            }
        }
    }

    private static var all: [UInt32: GlobalShortcut] = [:]
    @ObservationIgnored private let id: UInt32
    @ObservationIgnored private let action: () -> Void
    @ObservationIgnored private var shortcut: Shortcut?
    @ObservationIgnored private var hotKey: EventHotKeyRef?

    init(action: @escaping () -> Void) {
        id = UInt32(Self.all.count + 1)
        self.action = action
        if Self.all.isEmpty { Self.installHandler() }
        Self.all[id] = self
    }

    /// For the saved shortcut, at launch. One that another app has stays this one's, so that no other shortcut of
    /// MenuMan takes it while it is saved here. It works once it is free and a recording ends.
    func start(with saved: Shortcut?) {
        if !set(saved), let saved, !anotherHas(saved) { shortcut = saved }
    }

    /// - Returns: False if the shortcut can't be used. The one that worked before then goes on working.
    @discardableResult
    func set(_ new: Shortcut?) -> Bool {
        let old = shortcut
        shortcut = new
        let isSet = register()
        refused = isSet ? nil : new
        if !isSet {
            shortcut = old
            _ = register()
        }
        return isSet
    }

    private func register() -> Bool {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        guard let shortcut, !Self.isSuspended else { return true }
        guard !anotherHas(shortcut) else { return false }
        let modifiers = [(NSEvent.ModifierFlags.command, cmdKey), (.shift, shiftKey), (.option, optionKey),
                         (.control, controlKey)]
            .reduce(0) { shortcut.modifiers.contains($1.0) ? $0 | $1.1 : $0 }
        // Without "exclusive", macOS accepts a shortcut that another app holds exclusively, and it never fires.
        return RegisterEventHotKey(
            UInt32(shortcut.keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x4D4D_414E, id: id),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKey,
        ) == noErr
    }

    /// The label of the key doesn't count: a file and the recorder can name the same key differently.
    private func anotherHas(_ shortcut: Shortcut) -> Bool {
        Self.all.values.contains { $0 !== self && shortcut.isSameKeyPress(as: $0.shortcut) }
    }

    private static func installHandler() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressedID = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &pressedID,
            )
            let id = pressedID.id
            MainActor.assumeIsolated { GlobalShortcut.all[id]?.action() }
            return noErr
        }, 1, &pressed, nil, nil)
    }
}
