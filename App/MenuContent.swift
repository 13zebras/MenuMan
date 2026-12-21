import MenuManCore
import SwiftUI

/// The menu of MenuMan's icon.
struct MenuContent: View {
    let delegate: AppDelegate
    @Environment(\.openSettings) private var openSettings

    var body: some View {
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
        Button("Settings…") {
            NSApplication.shared.activate()
            delegate.apps.refresh()
            openSettings()
        }
        Toggle("Show Everything", isOn: Binding(
            get: { delegate.switches.isShowingEverything },
            set: delegate.switches.setShowingEverything,
        ))
        Divider()
        Button("Quit \(MenuManApp.name)") {
            NSApplication.shared.terminate(nil)
        }
    }
}
