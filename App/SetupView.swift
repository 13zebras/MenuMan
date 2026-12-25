import MenuManCore
import SwiftUI

/// Shows which permissions are missing, and how to give them. The steps follow the screens of macOS 27.3, and the texts
/// in the System Settings of 27.2 and 27.3.
///
/// macOS 27.3 can limit Full Disk Access to a folder, with Choose Folders. That isn't enough: with only that grant,
/// macOS 27.3 and 27.3.1 still refuse to let an app read the Control Center folder (13Z-1027).
struct SetupView: View {
    let permissions: Permissions

    private static let appFolder = (Bundle.main.bundleURL.deletingLastPathComponent().path as NSString)
        .abbreviatingWithTildeInPath

    var body: some View {
        let name = MenuManApp.name
        let missing = permissions.missing
        VStack(alignment: .leading, spacing: 16) {
            Text(missing.isEmpty
                ? "\(name) has both permissions. You can close this window."
                : "\(name) needs two permissions. This window shows when each one is granted.")
            PermissionBox(
                title: "Accessibility",
                reason: "Lets \(name) list the apps in the menu bar, open a hidden item, and tell empty menu bar space "
                    + "from a menu.",
                isGranted: !missing.contains(.accessibility),
            ) {
                accessibilitySteps
            }
            PermissionBox(
                title: "Control Center folder",
                reason: "Lets \(name) hide and show menu bar icons. macOS keeps the switches for them in this folder, "
                    + "and opens it only to apps with Full Disk Access, which covers all files.",
                isGranted: !missing.contains(.controlCenterFolder),
            ) {
                folderSteps
            }
            if !missing.isEmpty {
                Text("""
                If a permission still isn't shown as granted after the last step, quit \(name) from its icon in the \
                menu bar, and open it again.
                """)
                .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 480)
    }

    /// macOS 27.3 never shows its own message that asks for this, so the steps start in System Settings.
    @ViewBuilder
    private var accessibilitySteps: some View {
        let name = MenuManApp.name
        if #available(macOS 27.3, *) {
            Step(1) { settingsButton("Open System & App Protection Override", pane: "Privacy_Accessibility") }
            Step(2) {
                Text("""
                Click **+**, and select **\(name)**. If the menu doesn't show it, click **Choose App…** and \
                look in \(Self.appFolder).
                """)
            }
            Step(3) {
                Text(
                    "Click **Override System Protections**. **Choose Apps** isn't enough: \(name) needs all apps.",
                )
            }
            Step(4) {
                Text("""
                Click each **OK**, and then **Allow System & App Protection Override**. Enter your Mac's password.
                """)
            }
        } else {
            Step(1) { settingsButton("Open Device Control and Data Access", pane: "Privacy_Accessibility") }
            Step(2) { Text("Click **+**, and select **\(name)**. It is in \(Self.appFolder).") }
            Step(3) { Text("Enter your Mac's password if macOS asks for it, and check that **\(name)** is turned on.") }
        }
    }

    @ViewBuilder
    private var folderSteps: some View {
        let name = MenuManApp.name
        Step(1) { settingsButton("Open Privacy & Security", pane: "Privacy_AllFiles") }
        Step(2) { Text("Click **Full Disk Access**, unless it is already open.") }
        Step(3) { Text("Click **+**, select **\(name)** in \(Self.appFolder), and click **Add**.") }
        if #available(macOS 27.3, *) {
            Step(4) {
                Text("""
                Click **Bypass System Protections**. **Choose Folders** isn't enough: macOS then still blocks this \
                folder.
                """)
            }
            Step(5) {
                Text("Click each **OK**, and then **Turn On Full Disk Access**. Enter your Mac's password.")
            }
        } else {
            Step(4) { Text("Enter your Mac's password.") }
        }
        Text("If macOS asks to quit \(name), click **Quit & Reopen**.")
    }

    private func settingsButton(_ title: String, pane: String) -> some View {
        Button(title) {
            NSWorkspace.shared.open(URL(
                string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)",
            )!)
        }
    }
}

private struct PermissionBox<Steps: View>: View {
    let title: String
    let reason: String
    let isGranted: Bool
    @ViewBuilder let steps: Steps

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Label(
                        isGranted ? "Granted" : "Not granted",
                        systemImage: isGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    )
                    .foregroundStyle(isGranted ? .green : .orange)
                }
                Text(reason)
                if !isGranted {
                    Divider()
                    steps
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Step<Content: View>: View {
    let number: Int
    let content: Content

    init(_ number: Int, @ViewBuilder content: () -> Content) {
        self.number = number
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(number).").monospacedDigit()
            content
        }
    }
}
