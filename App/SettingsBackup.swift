import AppKit
import MenuManCore
import UniformTypeIdentifiers

/// The settings file: `SettingsFile` has its format, and the rules for what it may hold.
extension AppDelegate {
    func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(MenuManApp.name) Settings"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = SettingsFile(switches: switches, preferences: preferences, loginItem: loginItem)
            try file.data().write(to: url, options: .atomic)
        } catch {
            show(error, title: "The settings weren’t exported")
        }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try SettingsFile(data: Data(contentsOf: url), ownBundleID: Bundle.main.bundleIdentifier)
            // An open bar and a pick are of the lists that the file replaces.
            hiddenBar.close()
            apps.cancelPick()
            file.apply(
                to: switches, preferences: preferences, loginItem: loginItem,
                setHiddenBarShortcut: { hiddenBarShortcut.set($0) },
                setShowEverythingShortcut: { showEverythingShortcut.set($0) },
            )
        } catch {
            show(error, title: "The settings weren’t imported, and nothing has changed")
        }
    }

    private func show(_ error: any Error, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
