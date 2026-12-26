import MenuManCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let apps: MenuBarApps
    let switches: MenuBarSwitches
    @Bindable var preferences: Preferences
    let loginItem: LoginItem
    let hiddenBarShortcut: GlobalShortcut
    let showEverythingShortcut: GlobalShortcut
    let exportSettings: () -> Void
    let importSettings: () -> Void
    let restartMenuBar: () -> Void
    @Environment(\.appearsActive) private var appearsActive
    /// Of the screen with this window's title bar. Until the window is on a screen, it is that of the screen in use.
    @State private var screenHeight = NSScreen.main?.frame.height ?? 900
    @State private var exportButtonHeight: CGFloat = SettingsLayout.rowHeight

    /// Three columns that each fit the longest name of a setting with its switch, and the space between and around
    /// them.
    private static let width = 3 * SettingsLayout.column + 2 * SettingsLayout.gap + 2 * SettingsLayout.margin

    /// The window grows with the lists up to three quarters of the screen. Past that, each list scrolls.
    private var maxHeight: CGFloat {
        let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height
        return screenHeight * 0.75 - titleBar
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppLists(apps: apps, switches: switches)
            Divider()
            HStack(alignment: .top, spacing: SettingsLayout.gap) {
                hiddenBarSettings.overlay(alignment: .trailing) { columnDivider }
                closingSettings.overlay(alignment: .trailing) { columnDivider }
                generalSettings
            }
            // So that both dividers are as high as the longest column.
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(alignment: .bottom, spacing: 12) {
                lookSettings
                Spacer(minLength: 0)
                RestartMenuBarButton(size: exportButtonHeight, action: restartMenuBar)
            }
            .padding(.horizontal, SettingsLayout.inset)
        }
        .toggleStyle(.switch)
        .padding(SettingsLayout.margin)
        .frame(width: Self.width)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(ScreenHeightReader(height: $screenHeight))
        // After a visit to System Settings, and each time this window opens.
        .onChange(of: appearsActive, initial: true) {
            guard appearsActive else { return }
            apps.refresh()
            switches.refresh()
            loginItem.refresh()
        }
    }

    /// In the middle of the space between two columns.
    private var columnDivider: some View {
        Divider().offset(x: SettingsLayout.gap / 2)
    }

    private var hiddenBarSettings: some View {
        SettingsColumn {
            SettingRow("Hidden bar style") {
                Picker("Hidden bar style", selection: $preferences.barStyle) {
                    Text("Vertical").tag(HiddenBarStyle.vertical)
                    Text("Row").tag(HiddenBarStyle.horizontal)
                }
                .pickerStyle(.segmented)
            }
            SettingRow("Icon spacing") {
                // Without a step, since a step draws a tick mark for each point. The setting rounds by itself.
                Slider(value: $preferences.barSpacing.points, in: HiddenBarSpacing.range)
                    .frame(width: 120)
                    .accessibilityLabel("Icon spacing")
                Text("\(Int(preferences.barSpacing.points)) pt").monospacedDigit().frame(
                    width: 34,
                    alignment: .trailing,
                )
            }
            .disabled(preferences.barStyle != .horizontal)
            SettingRow("Hidden bar shortcut") {
                // A shortcut that can't be used isn't saved, so the one that works stays.
                ShortcutRecorder(setting: "hidden bar shortcut", shortcut: Binding(
                    get: { preferences.hiddenBarShortcut },
                    set: { if hiddenBarShortcut.set($0) { preferences.hiddenBarShortcut = $0 } },
                ))
            }
            shortcutWarning(hiddenBarShortcut)
        }
    }

    private var closingSettings: some View {
        SettingsColumn {
            Group {
                ToggleRow(
                    "Close when app is selected",
                    info: "Closes the hidden bar when the menu of the app that you selected opens.",
                    isOn: $preferences.barClosing.onPick,
                )
                ToggleRow(
                    "Close hidden bar when clicking elsewhere", isOn: $preferences.barClosing.onClickElsewhere,
                )
                SettingRow {
                    Text("Close after:")
                    Group {
                        Text("\(preferences.barClosing.seconds)")
                            .monospacedDigit()
                            .frame(minWidth: 18, alignment: .trailing)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.25)) }
                            .accessibilityHidden(true)
                        Stepper("Seconds", value: $preferences.barClosing.seconds, in: HiddenBarClosing.secondsRange)
                            .labelsHidden()
                            .controlSize(.small)
                            .accessibilityValue("\(preferences.barClosing.seconds)")
                    }
                    .disabled(!preferences.barClosing.afterSeconds)
                    Text("sec")
                } control: {
                    Toggle("Close after a time", isOn: $preferences.barClosing.afterSeconds).controlSize(.mini)
                }
            }
            .disabled(preferences.barClosing.onlyByUser)
            ToggleRow("Close only when clicking icon or pressing esc", isOn: $preferences.barClosing.onlyByUser)
        }
    }

    private var generalSettings: some View {
        SettingsColumn {
            SettingRow("Icon style") {
                Picker("Icon style", selection: $preferences.icon) {
                    ForEach(MenuBarIcon.allCases, id: \.self) { icon in
                        // Its images all have one size, so the names line up.
                        Label { Text(icon.name) } icon: { Image(nsImage: icon.image(mark: nil)) }.tag(icon)
                    }
                }
            }
            ToggleRow("Start at login", isOn: Binding(get: { loginItem.isOn }, set: setStartAtLogin))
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
            SettingRow("Show Everything shortcut") {
                ShortcutRecorder(setting: "Show Everything shortcut", shortcut: Binding(
                    get: { preferences.showEverythingShortcut },
                    set: { if showEverythingShortcut.set($0) { preferences.showEverythingShortcut = $0 } },
                ))
            }
            shortcutWarning(showEverythingShortcut)
            SettingRow("Settings file") {
                Button("Export…", action: exportSettings)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { exportButtonHeight = $0 }
                Button("Import…", action: importSettings)
            }
        }
    }

    /// The background and the border of the hidden bar, each as one row of radio buttons.
    private var lookSettings: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: SettingsLayout.rowSpacing) {
            GridRow {
                Text("Hidden bar background")
                HStack(spacing: 12) {
                    Picker("Hidden bar background", selection: $preferences.barLook.background) {
                        radioName("System").tag(HiddenBarLook.Background.system)
                        radioName("Glass").tag(HiddenBarLook.Background.glass)
                        radioName("Dark glass").tag(HiddenBarLook.Background.darkGlass)
                        Text("Custom color").tag(HiddenBarLook.Background.custom)
                    }
                    .pickerStyle(.radioGroup)
                    .horizontalRadioGroupLayout()
                    Group {
                        ColorPicker("Background color", selection: color(\.backgroundColor), supportsOpacity: false)
                        Slider(value: Binding(
                            get: { preferences.barLook.backgroundOpacity },
                            set: { preferences.barLook.backgroundOpacity = ($0 * 20).rounded() / 20 },
                        ), in: HiddenBarLook.opacityRange)
                            .frame(width: 120)
                            .accessibilityLabel("Background opacity")
                        Text("\(Int((preferences.barLook.backgroundOpacity * 100).rounded()))%")
                            .monospacedDigit()
                    }
                    .disabled(preferences.barLook.background != .custom)
                }
            }
            GridRow {
                Text("Hidden bar border")
                HStack(spacing: 12) {
                    // The custom colour is last, as for the background, so that its colour well follows it.
                    Picker("Hidden bar border", selection: $preferences.barLook.border) {
                        radioName("Hairline").tag(HiddenBarLook.Border.hairline)
                        radioName("Strong").tag(HiddenBarLook.Border.strong)
                        radioName("None").tag(HiddenBarLook.Border.none)
                        Text("Custom color").tag(HiddenBarLook.Border.custom)
                    }
                    .pickerStyle(.radioGroup)
                    .horizontalRadioGroupLayout()
                    ColorPicker("Border color", selection: color(\.borderColor), supportsOpacity: false)
                        .disabled(preferences.barLook.border != .custom)
                }
            }
        }
        .labelsHidden()
        .frame(minHeight: SettingsLayout.rowHeight)
    }

    /// A row of radio buttons leaves too little room between a name and the next button to tell whose name it is.
    private func radioName(_ name: String) -> some View {
        Text(name).padding(.trailing, 4)
    }

    private func color(_ path: WritableKeyPath<HiddenBarLook, BarColor>) -> Binding<Color> {
        Binding {
            let color = preferences.barLook[keyPath: path]
            return Color(.sRGB, red: color.red, green: color.green, blue: color.blue)
        } set: {
            guard let color = NSColor($0).usingColorSpace(.sRGB) else { return }
            preferences.barLook[keyPath: path] = BarColor(
                red: color.redComponent, green: color.greenComponent, blue: color.blueComponent,
            )
        }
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

/// Keeps the height of the screen that has the title bar of its window.
///
/// `NSScreen.main` is the screen of the window that has the keyboard, which can be another app's. `NSWindow.screen` is
/// the one with most of the window. A new height can change that, so between two screens, one above the other, the
/// window would grow and shrink without end. The title bar stays where it is.
private struct ScreenHeightReader: NSViewRepresentable {
    @Binding var height: CGFloat

    func makeNSView(context _: Context) -> ReaderView {
        ReaderView { height = $0 }
    }

    func updateNSView(_: ReaderView, context _: Context) {}

    final class ReaderView: NSView {
        private let onChange: (CGFloat) -> Void

        init(onChange: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
            NotificationCenter.default.addObserver(
                self, selector: #selector(read), name: NSApplication.didChangeScreenParametersNotification, object: nil,
            )
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) { fatalError("Not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // A move that also changes the size posts only the second one.
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(read), name: name, object: window)
            }
            read()
        }

        @objc private func read() {
            guard let frame = window?.frame else { return }
            let titleBar = NSPoint(x: frame.midX, y: frame.maxY)
            guard let screen = NSScreen.screens.first(where: { NSMouseInRect(titleBar, $0.frame, false) })
            else { return }
            onChange(screen.frame.height)
        }
    }
}

enum SettingsLayout {
    static let column: CGFloat = 344
    static let gap: CGFloat = 24
    static let margin: CGFloat = 20
    /// From the edge of a column to its text, so that a setting starts under the app icons of its list.
    static let inset: CGFloat = 12
    static let rowHeight: CGFloat = 24
    static let rowSpacing: CGFloat = 14
}

private struct SettingsColumn<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) { rows }
            .padding(.horizontal, SettingsLayout.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One setting on one line: its name, and its control at the end.
private struct SettingRow<Name: View, Control: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @ViewBuilder let name: Name
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) { name }.lineLimit(1).opacity(isEnabled ? 1 : 0.5)
            Spacer(minLength: 8)
            HStack(spacing: 6) { control }.labelsHidden().fixedSize()
        }
        .frame(minHeight: SettingsLayout.rowHeight)
    }
}

extension SettingRow where Name == TupleView<(Text, InfoButton?)> {
    /// - Parameter info: What the setting does, for a setting whose name doesn't say it.
    init(_ title: String, info: String? = nil, @ViewBuilder control: () -> Control) {
        self.init {
            Text(title)
            info.map { InfoButton(subject: title, text: $0) }
        } control: {
            control()
        }
    }
}

/// A setting that is on or off, with a switch that is as high as its name.
private struct ToggleRow: View {
    let title: String
    let info: String?
    @Binding var isOn: Bool

    init(_ title: String, info: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.info = info
        _isOn = isOn
    }

    var body: some View {
        SettingRow(title, info: info) { Toggle(title, isOn: $isOn).controlSize(.mini) }
    }
}

/// Explanations stay out of the window. A click on this shows one.
struct InfoButton: View {
    let subject: String
    let text: String
    @State private var isShown = false

    var body: some View {
        Button("About \(subject)", systemImage: "info.circle") { isShown.toggle() }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .popover(isPresented: $isShown, arrowEdge: .bottom) {
                Text(text)
                    // The name of a setting has one line, and its row sets that for all text in it.
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 250, alignment: .leading)
                    .padding(12)
            }
    }
}
