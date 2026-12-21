import AppKit
import Carbon.HIToolbox
import MenuManCore
import Observation

/// A shortcut that works while another app is in front, also in full screen. Carbon's hot keys need no permission.
@Observable
final class GlobalShortcut {
    /// True if macOS refused the shortcut, as it does for one that another app has registered.
    private(set) var isRefused = false

    /// While this is true, no shortcut works, and the keys reach the recorder in Settings.
    static var isSuspended = false {
        didSet { all.values.forEach { $0.register() } }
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

    func set(_ shortcut: Shortcut?) {
        self.shortcut = shortcut
        register()
    }

    private func register() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        isRefused = false
        guard let shortcut, !Self.isSuspended else { return }
        let modifiers = [(NSEvent.ModifierFlags.command, cmdKey), (.shift, shiftKey), (.option, optionKey),
                         (.control, controlKey)]
            .reduce(0) { shortcut.modifiers.contains($1.0) ? $0 | $1.1 : $0 }
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x4D4D_414E, id: id),
            GetApplicationEventTarget(), 0, &hotKey,
        )
        isRefused = status != noErr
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
