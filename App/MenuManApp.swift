import MenuManCore
import SwiftUI

@main
struct MenuManApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            if let problem = delegate.switches.problem {
                Text(problem.localizedDescription)
            }
            if !delegate.apps.hasAccessibility {
                Text("No Accessibility access, so apps may be missing.")
            }
            if !delegate.permissions.missing.isEmpty {
                Button("Set Up Permissions…") { delegate.openSetup() }
            }
            if delegate.switches.problem != nil || !delegate.apps.hasAccessibility {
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
        @ViewBuilder
        private var appList: some View {
            if delegate.apps.littleSnitchIsUnreadable {
                Text("Little Snitch can't be read.")
            }
            ForEach(delegate.apps.all) { app in
                Picker(selection: Binding(
                    get: { app.group },
                    set: { delegate.switches.move(app.id, to: $0) },
                )) {
                    Text("Visible").tag(MenuBarSwitches.Group.visible)
                    Text("Hidden").tag(MenuBarSwitches.Group.hidden)
                    Text("Always Hidden").tag(MenuBarSwitches.Group.alwaysHidden)
                } label: {
                    Label {
                        Text(app.isNew ? "\(app.name) (new)" : app.name)
                    } icon: {
                        Image(nsImage: app.icon)
                    }
                    .labelStyle(.titleAndIcon)
                }
            }
        }
    #endif

    /// "MenuMan", or "DEV MenuMan" in Debug builds.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "MenuMan"
}
