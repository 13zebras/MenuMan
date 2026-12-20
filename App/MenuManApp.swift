import SwiftUI

@main
struct MenuManApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Settings {
            SettingsView(preferences: delegate.preferences, loginItem: delegate.loginItem)
        }
    }

    /// "MenuMan", or "DEV MenuMan" in Debug builds.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "MenuMan"
}
