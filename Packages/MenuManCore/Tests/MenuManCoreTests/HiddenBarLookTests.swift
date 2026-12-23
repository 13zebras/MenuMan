import Foundation
@testable import MenuManCore
import Testing

private let own = settingsFileOwnID
private let valid = validSettingsFile

/// The spacing in points, and the background and the border of the hidden bar: saved, and in a settings file.
@MainActor
final class HiddenBarLookTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "MenuManTests-\(UUID())")
    private let defaults: UserDefaults

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A name would leave a file in ~/Library/Preferences, even after its removal.
        defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
    }

    isolated deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test(arguments: [("small", 4.0), ("medium", 8), ("large", 16), ("12", 12), ("2", 4), ("90", 24)])
    func `a spacing saved by name becomes the points that the name stood for`(saved: String, points: Double) {
        // A launch argument gives the points as text.
        defaults.set(saved, forKey: "hiddenBarSpacing")
        #expect(Preferences(defaults: defaults).barSpacing.points == points)
    }

    @Test
    func `the saved Text Input setting of an older version is ignored`() {
        defaults.set(false, forKey: "showsTextInput")
        defaults.set("large", forKey: "hiddenBarSpacing")
        let settings = Preferences(defaults: defaults)
        #expect(settings.barSpacing.points == 16)
        #expect(defaults.string(forKey: "hiddenBarSpacing") == "large", "Reading saves nothing")
    }

    @Test
    func `the look of the hidden bar survives a relaunch, and values that make no sense become the first`() throws {
        #expect(Preferences(defaults: defaults).barLook == HiddenBarLook())
        var look = HiddenBarLook()
        look.background = .custom
        look.backgroundColor = try #require(BarColor(hex: "#0a141e"))
        look.backgroundOpacity = 0.45
        look.border = .custom
        look.borderColor = BarColor(red: 1, green: 0.5, blue: 0)
        Preferences(defaults: defaults).barLook = look
        let saved = Preferences(defaults: defaults).barLook
        #expect(saved == look)
        #expect(saved.backgroundColor.hex == "#0A141E" && saved.borderColor.hex == "#FF8000")

        defaults.set(
            ["background": "mirror", "backgroundColor": "blue", "backgroundOpacity": 7, "border": 3],
            forKey: "hiddenBarLook",
        )
        var first = HiddenBarLook()
        first.backgroundOpacity = 1
        #expect(Preferences(defaults: defaults).barLook == first)
        look.backgroundOpacity = 0
        #expect(look.backgroundOpacity == 0.1)
    }

    /// The settings window shows both as whole numbers, and a whole number can't be made of them.
    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func `a saved value that is not a number becomes the first setting`(damaged: Double) {
        for saved in [damaged, "\(damaged)"] as [Any] {
            defaults.set(saved, forKey: "hiddenBarSpacing")
            #expect(Preferences(defaults: defaults).barSpacing.points == 8, "\(saved)")
        }
        defaults.set(["background": "custom", "backgroundOpacity": damaged], forKey: "hiddenBarLook")
        let look = Preferences(defaults: defaults).barLook
        #expect(look.background == .custom && look.backgroundOpacity == 0.7)

        var spacing = HiddenBarSpacing(16)
        spacing.points = damaged
        #expect(spacing.points == 8)
        var changed = HiddenBarLook()
        changed.backgroundOpacity = damaged
        #expect(changed.backgroundOpacity == 0.7)
    }

    @Test
    func `a colour is six hex digits after a number sign`() {
        #expect(BarColor(hex: "#1D3557")?.hex == "#1D3557")
        #expect(BarColor(hex: "#ffffff") == BarColor(red: 1, green: 1, blue: 1))
        for wrong in ["", "#", "1D3557", "#1D355", "#1D35577", "#1D355G", "#+D3557", "blue"] {
            #expect(BarColor(hex: wrong) == nil, "\(wrong)")
        }
    }

    @Test
    func `a custom background gets the text that is easier to read on it`() throws {
        func look(_ hex: String, _ opacity: Double) throws -> HiddenBarLook {
            var look = HiddenBarLook()
            look.background = .custom
            look.backgroundColor = try #require(BarColor(hex: hex))
            look.backgroundOpacity = opacity
            return look
        }
        for inDarkMode in [false, true] {
            #expect(try look("#1D3557", 1).isDark(inDarkMode: inDarkMode), "Navy takes light text")
            #expect(try !look("#FFE066", 1).isDark(inDarkMode: inDarkMode), "Yellow takes dark text")
            #expect(try !look("#858585", 1).isDark(inDarkMode: inDarkMode), "So does middle grey")
        }
        // A colour that is nearly clear is as dark as the desktop behind it.
        #expect(try look("#FFFFFF", 0.1).isDark(inDarkMode: true))
        #expect(try !look("#000000", 0.1).isDark(inDarkMode: false))

        var other = HiddenBarLook()
        #expect(other.isDark(inDarkMode: true) && !other.isDark(inDarkMode: false))
        other.background = .darkGlass
        #expect(other.isDark(inDarkMode: false))
    }

    @Test
    func `reads a file from before the settings redesign`() throws {
        var file = try SettingsFile(data: Data(oldSettingsFile.utf8), ownBundleID: own)
        #expect(file.hiddenBarSpacing.points == 16, "Large was 16 points")
        #expect(file.hiddenBarLook == HiddenBarLook(), "A file without a look gives the first one")
        // But for the look, it is the file of today. Its Text Input setting is ignored.
        file.hiddenBarLook = try SettingsFile(data: Data(valid.utf8), ownBundleID: own).hiddenBarLook
        #expect(try file == SettingsFile(data: Data(valid.utf8), ownBundleID: own))

        let install = SettingsInstall(defaults: defaults)
        try install.importFile(oldSettingsFile)
        #expect(install.preferences.barSpacing.points == 16 && install.switches.hidden == [
            settingsFileMissingApp,
            caffeine,
        ])
        for (name, points) in [("small", 4.0), ("medium", 8)] {
            let old = oldSettingsFile.replacingOccurrences(of: "\"large\"", with: "\"\(name)\"")
            #expect(try SettingsFile(data: Data(old.utf8), ownBundleID: own).hiddenBarSpacing.points == points)
        }
    }

    @Test
    func `a look in a file may leave parts out`() throws {
        let file = try SettingsFile(
            data: Data(#"{"version": 1, "hiddenApps": [], "alwaysHiddenApps": [], "hiddenBarLook": {"border": "none"}}"#
                .utf8),
            ownBundleID: own,
        )
        var look = HiddenBarLook()
        look.border = .none
        #expect(file.hiddenBarLook == look)
    }
}
