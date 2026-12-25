import Foundation

/// One of Apple's own menu bar items that MenuMan can hide. The list is fixed. What is not in it can't be hidden: the
/// clock, Control Center's icon, and the recording, microphone, and camera indicators.
public struct AppleItem: Sendable, Equatable {
    /// What the lists hold. The bundle ID of the item's app, or for a Control Center module, the identifier of its
    /// item in the menu bar.
    public let id: String
    public let name: String
    /// An SF Symbol. MenuMan can't read the item's own icon.
    public let symbol: String
    /// The module's key in Control Center's settings. Nil for an app: MenuMan adds an "Allow in Menu Bar" record for
    /// it, which macOS doesn't make for its own apps.
    public let module: String?

    /// Control Center opens the panels of its modules.
    static let controlCenter = "com.apple.controlcenter"
    /// The app that shows Spotlight's icon.
    static let spotlight = "com.apple.campo"

    public static let all = [
        // SystemUIServer shows every older menu extra, so they hide together.
        AppleItem("com.apple.systemuiserver", "Time Machine, VPN, and Other Extras", "clock.arrow.circlepath"),
        AppleItem("com.apple.TextInputMenuAgent", "Text Input", "keyboard"),
        AppleItem(spotlight, "Spotlight", "magnifyingglass"),
        AppleItem("com.apple.menuextra.wifi", "Wi‑Fi", "wifi", module: "WiFi"),
        AppleItem("com.apple.menuextra.bluetooth", "Bluetooth", "dot.radiowaves.right", module: "Bluetooth"),
        AppleItem("com.apple.menuextra.sound", "Sound", "speaker.wave.2.fill", module: "Sound"),
        AppleItem("com.apple.menuextra.display", "Display", "display", module: "Display"),
        AppleItem("com.apple.menuextra.focusmode", "Focus", "moon.fill", module: "FocusModes"),
        AppleItem(
            "com.apple.menuextra.screen-mirroring", "Screen Mirroring", "rectangle.on.rectangle",
            module: "ScreenMirroring",
        ),
        AppleItem("com.apple.menuextra.airdrop", "AirDrop", "dot.radiowaves.left.and.right", module: "AirDrop"),
        AppleItem(
            "com.apple.menuextra.accessibility-shortcuts", "Accessibility Shortcuts", "accessibility",
            module: "AccessibilityShortcuts",
        ),
        AppleItem("com.apple.menuextra.hearing", "Hearing", "ear", module: "Hearing"),
        AppleItem(
            "com.apple.menuextra.musicrecognition",
            "Music Recognition",
            "music.note",
            module: "MusicRecognition",
        ),
        AppleItem("com.apple.menuextra.voice-control", "Voice Control", "waveform", module: "VoiceControl"),
        AppleItem("com.apple.menuextra.user", "Fast User Switching", "person.crop.circle", module: "UserSwitcher"),
    ]

    private init(_ id: String, _ name: String, _ symbol: String, module: String? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.module = module
    }

    static func with(id: String) -> AppleItem? {
        all.first { $0.id == id }
    }

    /// The bundle ID of the app that runs an item, and opens what a press on it opens.
    static func owner(of id: String) -> String {
        with(id: id)?.module == nil ? id : controlCenter
    }

    /// Whether this is a Control Center module, which is never the app in front.
    public static func isModule(_ id: String) -> Bool {
        with(id: id)?.module != nil
    }

    /// Whether MenuMan adds the record that hides this app's item.
    static func needsRecord(_ id: String) -> Bool {
        with(id: id).map { $0.module == nil } ?? false
    }
}

/// Control Center's own setting for each of its modules: whether it shows in the menu bar. Tests use a made-up one.
@MainActor
public protocol ModuleStore {
    func value(of module: String) throws -> Any?
    /// Nil removes the setting. Throws unless the setting then has that value.
    func set(_ value: Any?, for module: String) throws
    /// Calls `onChange` after each change, MenuMan's own included. Does nothing if it's already watching.
    func watch(onChange: @escaping @MainActor () -> Void)
    func stopWatching()
}

/// Control Center's values for a module that always shows in the menu bar, and for one that never does.
enum ModuleValue {
    static let shown = 18
    static let hidden = 8

    /// Whether a setting keeps the module out of the menu bar. Nil if there is none, or not one of macOS's.
    static func hides(_ value: Any?) -> Bool? {
        (value as? Int).map { $0 & hidden != 0 }
    }
}

/// Control Center notices a change at once. It keeps one set of these settings for each Mac.
public final class ControlCenterModules: ModuleStore {
    private let domain = AppleItem.controlCenter as CFString
    private var observer: ModuleObserver?

    public init() {}

    public func value(of module: String) throws -> Any? {
        // System Settings may have changed it.
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) else {
            throw SwitchProblem.unreadable
        }
        return CFPreferencesCopyValue(module as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }

    public func set(_ value: Any?, for module: String) throws {
        CFPreferencesSetValue(
            module as CFString, value.map { $0 as CFPropertyList }, domain, kCFPreferencesCurrentUser,
            kCFPreferencesCurrentHost,
        )
        guard try self.value(of: module) as? NSObject == value as? NSObject else { throw SwitchProblem.writeFailed }
    }

    public func watch(onChange: @escaping @MainActor () -> Void) {
        guard observer == nil else { return }
        observer = ModuleObserver(domain: AppleItem.controlCenter) { [weak self] in
            Task { @MainActor in
                // It may have stopped watching in the meantime.
                if self?.observer != nil { onChange() }
            }
        }
    }

    public func stopWatching() {
        observer = nil
    }
}

/// Hears of a change by any process within milliseconds, also of the settings for this Mac only.
private final class ModuleObserver: NSObject {
    private let settings: UserDefaults?
    private let keys = AppleItem.all.compactMap(\.module)
    private let onChange: @Sendable () -> Void

    init(domain: String, onChange: @escaping @Sendable () -> Void) {
        settings = UserDefaults(suiteName: domain)
        self.onChange = onChange
        super.init()
        for key in keys { settings?.addObserver(self, forKeyPath: key, context: nil) }
    }

    deinit {
        for key in keys { settings?.removeObserver(self, forKeyPath: key) }
    }

    // swiftlint:disable:next block_based_kvo
    override func observeValue(
        forKeyPath _: String?, of _: Any?, change _: [NSKeyValueChangeKey: Any]?, context _: UnsafeMutableRawPointer?,
    ) {
        onChange()
    }
}
