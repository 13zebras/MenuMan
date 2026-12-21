import MenuManCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    let loginItem: LoginItem
    let hiddenBarShortcut: GlobalShortcut
    let showEverythingShortcut: GlobalShortcut

    var body: some View {
        Form {
            Picker(selection: $preferences.icon) {
                ForEach(MenuBarIcon.allCases, id: \.self) { icon in
                    Label(icon.name, systemImage: icon.symbolName).tag(icon)
                }
            } label: {
                Text("Icon style")
                Text("Sets the icon that \(MenuManApp.name) shows in the menu bar.")
            }
            Picker(selection: $preferences.barStyle) {
                Text("Vertical list").tag(HiddenBarStyle.vertical)
                Text("Horizontal row").tag(HiddenBarStyle.horizontal)
            } label: {
                Text("Hidden bar style")
                Text("Shows hidden apps in a list with names or a row of icons.")
            }
            Picker(selection: $preferences.barSpacing) {
                Text("Small").tag(HiddenBarSpacing.small)
                Text("Medium").tag(HiddenBarSpacing.medium)
                Text("Large").tag(HiddenBarSpacing.large)
            } label: {
                Text("Icon spacing")
                Text("Sets the space between icons in the horizontal row.")
            }
            .disabled(preferences.barStyle != .horizontal)
            LabeledContent {
                // A shortcut that can't be used isn't saved, so the one that works stays.
                ShortcutRecorder(shortcut: Binding(
                    get: { preferences.hiddenBarShortcut },
                    set: { if hiddenBarShortcut.set($0) { preferences.hiddenBarShortcut = $0 } },
                ))
            } label: {
                Text("Hidden bar shortcut")
                Text("Opens and closes the hidden bar from every app.")
            }
            LabeledContent {
                ShortcutRecorder(shortcut: Binding(
                    get: { preferences.showEverythingShortcut },
                    set: { if showEverythingShortcut.set($0) { preferences.showEverythingShortcut = $0 } },
                ))
            } label: {
                Text("Show Everything shortcut")
                Text("Shows or hides all apps in Hidden and Always Hidden.")
            }
            if let refused = hiddenBarShortcut.refused ?? showEverythingShortcut.refused {
                Label(
                    "\(refused.description) can't be used. Another app or another shortcut uses it.",
                    systemImage: "exclamationmark.triangle.fill",
                )
            }
            Toggle(isOn: Binding(get: { loginItem.isOn }, set: setStartAtLogin)) {
                Text("Start at login")
                Text("Opens \(MenuManApp.name) when you log in to your Mac.")
            }
            if loginItem.needsApproval {
                LabeledContent {
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                } label: {
                    Label(
                        "\(MenuManApp.name) is turned off in System Settings > General > Login Items & Extensions.",
                        systemImage: "exclamationmark.triangle.fill",
                    )
                }
            }
            if let error = loginItem.error {
                Label("Start at login didn't change: \(error)", systemImage: "exclamationmark.triangle.fill")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        // After a visit to System Settings, and each time this window opens.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            loginItem.refresh()
        }
    }

    private func setStartAtLogin(_ isOn: Bool) {
        loginItem.setOn(isOn)
        // Only System Settings can turn it on then.
        if isOn, loginItem.needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
