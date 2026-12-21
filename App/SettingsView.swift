import MenuManCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    let loginItem: LoginItem
    let hiddenBarShortcut: GlobalShortcut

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
                Text("""
                Opens and closes the hidden bar from every app, and other apps don't get this shortcut while \
                \(MenuManApp.name) runs.
                """)
            }
            if let refused = hiddenBarShortcut.refused {
                Label(
                    "\(refused.description) can't be used. Another app or another shortcut uses it.",
                    systemImage: "exclamationmark.triangle.fill",
                )
            }
            Group {
                Toggle(isOn: $preferences.barClosing.onPick) {
                    Text("Close when an app is picked")
                    Text("Closes the hidden bar when the menu of the app that you picked opens.")
                }
                Toggle(isOn: $preferences.barClosing.onClickElsewhere) {
                    Text("Close on a click elsewhere")
                    Text("Closes the hidden bar when you click outside it.")
                }
                Toggle(isOn: $preferences.barClosing.afterSeconds) {
                    Text("Close after a time")
                    Text("Closes the hidden bar after the seconds below, unless the pointer is over it.")
                }
                Stepper(value: $preferences.barClosing.seconds, in: HiddenBarClosing.secondsRange) {
                    Text("Seconds: \(preferences.barClosing.seconds)")
                    Text("Sets how long the hidden bar stays open.")
                }
                .disabled(!preferences.barClosing.afterSeconds)
            }
            .disabled(preferences.barClosing.onlyByUser)
            Toggle(isOn: $preferences.barClosing.onlyByUser) {
                Text("Close only when you close it")
                Text("Keeps the hidden bar open until you press Escape, or repeat the action that opened it.")
            }
            Toggle(isOn: $preferences.showsTextInput) {
                Text("Text Input in the hidden bar")
                Text("""
                Adds an entry for the input sources, Emoji & Symbols, and Keyboard Viewer, for when the Text Input \
                icon of macOS is turned off.
                """)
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
