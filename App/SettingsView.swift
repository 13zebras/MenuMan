import CoreTransferable
import MenuManCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let apps: MenuBarApps
    let switches: MenuBarSwitches
    @Bindable var preferences: Preferences
    let loginItem: LoginItem
    let hiddenBarShortcut: GlobalShortcut
    let showEverythingShortcut: GlobalShortcut
    let exportSettings: () -> Void
    let importSettings: () -> Void
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppLists(apps: apps, switches: switches)
            Divider()
            HStack(alignment: .top, spacing: 16) {
                hiddenBarSettings
                Divider()
                closingSettings
                Divider()
                generalSettings
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 1120, height: 590)
        // After a visit to System Settings, and each time this window opens.
        .onChange(of: appearsActive, initial: true) {
            guard appearsActive else { return }
            apps.refresh()
            loginItem.refresh()
        }
    }

    private var hiddenBarSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingRow("Hidden bar style", "Show app names in a list or icons in a row.") {
                Picker("Hidden bar style", selection: $preferences.barStyle) {
                    Text("Vertical list").tag(HiddenBarStyle.vertical)
                    Text("Horizontal row").tag(HiddenBarStyle.horizontal)
                }
            }
            SettingRow("Icon spacing", "Set the space between icons in the horizontal row.") {
                Picker("Icon spacing", selection: $preferences.barSpacing) {
                    Text("Small").tag(HiddenBarSpacing.small)
                    Text("Medium").tag(HiddenBarSpacing.medium)
                    Text("Large").tag(HiddenBarSpacing.large)
                }
            }
            .disabled(preferences.barStyle != .horizontal)
            SettingRow(
                "Text Input entry",
                "Adds input sources, Emoji & Symbols, and Keyboard Viewer to the hidden bar.",
            ) {
                Toggle("Text Input entry", isOn: $preferences.showsTextInput).toggleStyle(.switch)
            }
            SettingRow("Hidden bar shortcut", """
            Opens and closes the hidden bar from every app, and other apps don't get this shortcut while \
            \(MenuManApp.name) runs.
            """) {
                // A shortcut that can't be used isn't saved, so the one that works stays.
                ShortcutRecorder(setting: "hidden bar shortcut", shortcut: Binding(
                    get: { preferences.hiddenBarShortcut },
                    set: { if hiddenBarShortcut.set($0) { preferences.hiddenBarShortcut = $0 } },
                ))
            }
            shortcutWarning(hiddenBarShortcut)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var closingSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                SettingRow(
                    "Close when an app is picked",
                    "Closes the hidden bar when the menu of the app that you picked opens.",
                ) {
                    Toggle("Close when an app is picked", isOn: $preferences.barClosing.onPick)
                }
                SettingRow("Close on a click elsewhere", "Closes the hidden bar when you click outside it.") {
                    Toggle("Close on a click elsewhere", isOn: $preferences.barClosing.onClickElsewhere)
                }
                SettingRow(
                    "Close after a time",
                    "Closes the hidden bar after the seconds below, unless the pointer is over it.",
                ) {
                    Toggle("Close after a time", isOn: $preferences.barClosing.afterSeconds)
                }
                SettingRow("Seconds: \(preferences.barClosing.seconds)", "Sets how long the hidden bar stays open.") {
                    Stepper("Seconds", value: $preferences.barClosing.seconds, in: HiddenBarClosing.secondsRange)
                }
                .disabled(!preferences.barClosing.afterSeconds)
            }
            .disabled(preferences.barClosing.onlyByUser)
            SettingRow(
                "Close only when you close it",
                "Keeps the hidden bar open until you press Escape, or repeat the action that opened it.",
            ) {
                Toggle("Close only when you close it", isOn: $preferences.barClosing.onlyByUser)
            }
        }
        .toggleStyle(.switch)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingRow("Icon style", "Choose the icon for \(MenuManApp.name) in the menu bar.") {
                Picker("Icon style", selection: $preferences.icon) {
                    ForEach(MenuBarIcon.allCases, id: \.self) { icon in
                        Label(icon.name, systemImage: icon.symbolName).tag(icon)
                    }
                }
            }
            SettingRow("Start at login", "Open \(MenuManApp.name) when you log in to your Mac.") {
                Toggle("Start at login", isOn: Binding(get: { loginItem.isOn }, set: setStartAtLogin))
                    .toggleStyle(.switch)
            }
            if loginItem.needsApproval {
                HStack {
                    Label(
                        "\(MenuManApp.name) is turned off in System Settings > General > Login Items & Extensions.",
                        systemImage: "exclamationmark.triangle.fill",
                    )
                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let error = loginItem.error {
                Label("Start at login didn't change: \(error)", systemImage: "exclamationmark.triangle.fill")
            }
            SettingRow("Show Everything shortcut", "Shows or hides the icons of apps in Hidden and Always Hidden.") {
                ShortcutRecorder(setting: "Show Everything shortcut", shortcut: Binding(
                    get: { preferences.showEverythingShortcut },
                    set: { if showEverythingShortcut.set($0) { preferences.showEverythingShortcut = $0 } },
                ))
            }
            shortcutWarning(showEverythingShortcut)
            SettingRow(
                "Settings file",
                "Export saves the lists and every setting to a file, and Import replaces them with those of a file.",
            ) {
                HStack {
                    Button("Export…", action: exportSettings)
                    Button("Import…", action: importSettings)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func shortcutWarning(_ shortcut: GlobalShortcut) -> some View {
        if let refused = shortcut.refused {
            Label(
                "\(refused.description) can't be used. Another app or another shortcut uses it.",
                systemImage: "exclamationmark.triangle.fill",
            )
        }
    }

    private func setStartAtLogin(_ isOn: Bool) {
        loginItem.setOn(isOn)
        // Only System Settings can turn it on then.
        if isOn, loginItem.needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

private struct SettingRow<Control: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let explanation: String
    let control: Control

    init(_ title: String, _ explanation: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.explanation = explanation
        self.control = control()
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(explanation).font(.callout).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .opacity(isEnabled ? 1 : 0.5)
            Spacer()
            control.labelsHidden().fixedSize()
        }
    }
}

private struct AppLists: View {
    let apps: MenuBarApps
    let switches: MenuBarSwitches
    @State private var dragSource = UUID()
    @State private var insertion: Int?
    private let rowHeight: CGFloat = 30

    var body: some View {
        let all = apps.all
        VStack(alignment: .leading, spacing: 10) {
            if switches.isShowingEverything {
                Label(
                    "Show Everything is on. Turn it off to hide apps in Hidden and Always Hidden.",
                    systemImage: "eye.fill",
                )
            } else {
                Text("Drag apps between lists to hide or show them. If an app has two icons, both hide together.")
            }
            HStack(spacing: 12) {
                column(
                    "Visible", "Command-drag icons in the menu bar to reorder them.",
                    group: .visible, rows: all.filter { $0.group == .visible },
                )
                column(
                    "Hidden", "Drag apps up or down to set the order in the hidden bar.",
                    group: .hidden, rows: apps.hiddenList,
                )
                column(
                    "Always Hidden", switches.isShowingEverything
                        ? "These apps stay out of the hidden bar."
                        : "These apps stay out of the menu bar and the hidden bar.",
                    group: .alwaysHidden, rows: all.filter { $0.group == .alwaysHidden },
                )
            }
            if apps.littleSnitchIsUnreadable {
                Label(
                    "In Little Snitch, turn on Security > Allow GUI Scripting access to Little Snitch.",
                    systemImage: "info.circle",
                )
            }
            if let problem = switches.problem {
                HStack {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    Button("Try Again") { switches.retry() }
                }
            }
        }
    }

    private func column(
        _ title: String, _ explanation: String, group: MenuBarSwitches.Group, rows: [MenuBarApp],
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text(rows.count == 1 ? "1 app" : "\(rows.count) apps").foregroundStyle(.secondary)
                }
                Text(explanation).font(.callout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                Divider()
                // The drag gestures of List and the row can both stay active after a drop on macOS 27.
                GeometryReader { size in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(rows) { app in
                                row(app, in: rows)
                                    .frame(height: rowHeight)
                                    .padding(.horizontal, 6)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: size.size.height, alignment: .top)
                        .contentShape(Rectangle())
                        .overlay {
                            if rows.isEmpty { Text("Drop apps here").foregroundStyle(.secondary) }
                        }
                        .overlay(alignment: .top) {
                            if group == .hidden, let insertion {
                                Rectangle().fill(.tint).frame(height: 2)
                                    .offset(y: max(0, CGFloat(insertion) * rowHeight - 2))
                            }
                        }
                        .dropDestination(for: DraggedApp.self) { items, session in
                            drop(items, into: group, at: offset(session, in: rows), in: rows)
                        }
                        .onDropSessionUpdated { session in
                            guard group == .hidden, session.localSession != nil else { return }
                            switch session.phase {
                            case .entering, .active: insertion = offset(session, in: rows)
                            default: insertion = nil
                            }
                        }
                    }
                    .accessibilityLabel(title)
                }
            }
            .padding(6)
        }
        .frame(maxWidth: .infinity)
    }

    private func offset(_ session: DropSession, in rows: [MenuBarApp]) -> Int {
        min(rows.count, max(0, Int((session.location.y / rowHeight).rounded())))
    }

    private func drop(_ items: [DraggedApp], into group: MenuBarSwitches.Group, at offset: Int, in rows: [MenuBarApp]) {
        guard let item = items.first, item.source == dragSource,
              let app = apps.all.first(where: { $0.id == item.bundleID }) else { return }
        if group == .hidden {
            switches.dropInHidden(app.id, at: offset, in: rows)
        } else if app.group != group || app.isNew {
            switches.move(app.id, to: group)
        }
    }

    private func row(_ app: MenuBarApp, in rows: [MenuBarApp]) -> some View {
        let off = app.group == .visible && switches.isAllowed[app.id] == false
        let offLabel = switches.isWaitingToShow(app.id) ? "Still off" : "Off in System Settings"
        let index = app.group == .hidden ? rows.firstIndex(where: { $0.id == app.id }) : nil
        let waiting = "Waiting for menu bar switch"
        let status = [
            app.isNew ? "New" : nil,
            off ? offLabel : nil,
            app.isWaitingForSwitch ? waiting : nil,
            app.isInstalled ? nil : "Not installed",
            index.map { "Hidden, \($0 + 1) of \(rows.count)" },
        ].compactMap(\.self).joined(separator: ", ")
        return HStack {
            HStack {
                Image(nsImage: app.icon).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                Text(app.name).lineLimit(1).help(app.name)
                Spacer()
                if app.isNew { Text("New").font(.caption.bold()).foregroundStyle(.tint) }
                if off { Text(offLabel).font(.caption).foregroundStyle(.secondary) }
                if app.isWaitingForSwitch {
                    Text(waiting).font(.caption).foregroundStyle(.secondary)
                        // It may have no icon at all, as an app from an imported file.
                        .help("macOS has no switch for \(app.name) yet. \(MenuManApp.name) can hide its icon once "
                            + "there is one.")
                }
                if !app.isInstalled { Text("Not installed").font(.caption).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
            .draggable(DraggedApp(source: dragSource, bundleID: app.id))
            if index != nil { ShowRulesButton(app: app, apps: apps, switches: switches) }
            Menu {
                moves(of: app, off: off, index: index, in: rows)
            } label: {
                Label("Move \(app.name)", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("Move \(app.name)")
            .accessibilityValue(status)
            .fixedSize()
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func moves(of app: MenuBarApp, off: Bool, index: Int?, in rows: [MenuBarApp]) -> some View {
        if app.group != .visible {
            Button("Move to Visible") { switches.move(app.id, to: .visible) }
        } else if off || app.isNew {
            Button(off ? "Turn On in Menu Bar" : "Keep Visible") { switches.move(app.id, to: .visible) }
        }
        if app.group != .hidden {
            Button("Move to Hidden") { switches.move(app.id, to: .hidden) }
        }
        if app.group != .alwaysHidden {
            Button("Move to Always Hidden") { switches.move(app.id, to: .alwaysHidden) }
        }
        if let index {
            Divider()
            Button("Move Up") { switches.dropInHidden(app.id, at: index - 1, in: rows) }
                .disabled(index == 0)
            Button("Move Down") { switches.dropInHidden(app.id, at: index + 2, in: rows) }
                .disabled(index == rows.count - 1)
        }
    }
}

private nonisolated struct DraggedApp: Codable, Transferable {
    let source: UUID
    let bundleID: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}
