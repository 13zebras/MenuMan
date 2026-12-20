import MenuManCore
import SwiftUI

@main
struct MenuManApp: App {
    var body: some Scene {
        MenuBarExtra {
            Button("Quit \(Self.name)") {
                NSApplication.shared.terminate(nil)
            }
        } label: {
            // VoiceOver would read out the symbol's own name otherwise: "Go Down".
            Image(systemName: MenuBarIcon.symbolName).accessibilityLabel(Self.name)
        }
    }

    /// "MenuMan", or "DEV MenuMan" in Debug builds.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "MenuMan"
}
