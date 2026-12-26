import SwiftUI

@main
struct MenuManApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Settings {
            SettingsView(
                apps: delegate.apps, switches: delegate.switches,
                preferences: delegate.preferences, loginItem: delegate.loginItem,
                hiddenBarShortcut: delegate.hiddenBarShortcut,
                showEverythingShortcut: delegate.showEverythingShortcut,
                exportSettings: delegate.exportSettings, importSettings: delegate.importSettings,
                restartMenuBar: delegate.restartMenuBar,
            )
        }
    }

    /// "MenuMan", or "DEV MenuMan" in Debug builds.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "MenuMan"
}
