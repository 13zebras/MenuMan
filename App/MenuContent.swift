import MenuManCore
import SwiftUI

/// The menu of MenuMan's icon.
struct MenuContent: View {
    let delegate: AppDelegate
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // The full text is too long for a menu. Settings shows it, with Try Again.
        if delegate.switches.problem != nil {
            Button("Error: open Settings", action: showSettings)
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
        Button("Settings…", action: showSettings)
        Toggle("Show Everything", isOn: Binding(
            get: { delegate.switches.isShowingEverything },
            set: delegate.switches.setShowingEverything,
        ))
        Divider()
        Button("Quit \(MenuManApp.name)") {
            NSApplication.shared.terminate(nil)
        }
    }

    private func showSettings() {
        NSApplication.shared.activate()
        openSettings()
    }
}
