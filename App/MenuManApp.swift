import MenuManCore
import SwiftUI

@main
struct MenuManApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            if let problem = delegate.switches.problem {
                Text(problem.localizedDescription)
                Divider()
            }
            #if DEBUG
                // shortcut: a list for testing, remove it when Settings has the three lists (13Z-1004)
                appList
                Divider()
            #endif
            Button("Quit \(Self.name)") {
                NSApplication.shared.terminate(nil)
            }
        } label: {
            // VoiceOver would read out the symbol's own name otherwise: "Go Down".
            Image(systemName: MenuBarIcon.symbolName).accessibilityLabel(Self.name)
        }
    }

    #if DEBUG
        private var appList: some View {
            ForEach(delegate.switches.isAllowed.keys.sorted(), id: \.self) { bundleID in
                if bundleID != Bundle.main.bundleIdentifier {
                    Picker(bundleID, selection: Binding(
                        get: { delegate.switches.group(of: bundleID) },
                        set: { delegate.switches.move(bundleID, to: $0) },
                    )) {
                        Text("Visible").tag(MenuBarSwitches.Group.visible)
                        Text("Hidden").tag(MenuBarSwitches.Group.hidden)
                        Text("Always Hidden").tag(MenuBarSwitches.Group.alwaysHidden)
                    }
                }
            }
        }
    #endif

    /// "MenuMan", or "DEV MenuMan" in Debug builds.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "MenuMan"
}
