import MenuManCore
import SwiftUI
import UniformTypeIdentifiers

struct ShowRulesButton: View {
    let app: MenuBarApp
    let apps: MenuBarApps
    let switches: MenuBarSwitches
    @State private var editing = false
    @State private var error: String?

    private var rules: ShowRules {
        get { switches.showRules[app.id] ?? ShowRules() }
        nonmutating set { switches.setRules(newValue, for: app.id) }
    }

    private var reason: String? {
        switch switches.showReason(for: app.id) {
        case .frontmost: "Front app"
        case .launched: "Just launched"
        case .battery: "On battery"
        case .external: "On power"
        case let .companion(id): "\(name(id)) running"
        case .menuOpen: "Menu open"
        case nil: nil
        }
    }

    var body: some View {
        Button {
            error = nil
            editing = true
        } label: {
            Label(reason ?? (rules == ShowRules() ? "Rules" : "Rules set"),
                  systemImage: reason != nil ? "eye.fill" : "slider.horizontal.3")
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(rules == ShowRules() ? Color.secondary : Color.accentColor)
        }
        .buttonStyle(.borderless)
        .help("Show rules for \(app.name)")
        .accessibilityLabel("Show rules for \(app.name)")
        .accessibilityValue(reason ?? (rules == ShowRules() ? "No rules" : "Rules set"))
        .sheet(isPresented: $editing) { editor }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Show rules for \(app.name)").font(.headline)
            Text("Show the icon when any rule applies. Moving the app out of Hidden removes its rules.")
                .foregroundStyle(.secondary)
            Divider()
            Toggle("Show while this app is in front.", isOn: Binding(
                get: { rules.frontmost }, set: { rules.frontmost = $0 },
            ))
            HStack {
                let seconds = rules.launchSeconds ?? 10
                Toggle("Show for \(seconds) \(seconds == 1 ? "second" : "seconds") after launch.", isOn: Binding(
                    get: { rules.launchSeconds != nil }, set: { rules.launchSeconds = $0 ? 10 : nil },
                ))
                Stepper("Seconds", value: Binding(
                    get: { seconds }, set: { rules.launchSeconds = $0 },
                ), in: ShowRules.secondsRange)
                    .labelsHidden()
                    .disabled(rules.launchSeconds == nil)
            }
            Picker("Show while the Mac uses this power source.", selection: Binding(
                get: { rules.power }, set: { rules.power = $0 },
            )) {
                Text("Off").tag(ShowRules.Power?.none)
                Text("Battery").tag(ShowRules.Power.battery)
                Text("External power").tag(ShowRules.Power.external)
            }
            .accessibilityLabel("Show while the Mac uses this power source.")
            Text("Show while the chosen app is running.")
            HStack {
                Button("Choose App…", action: choose)
                if let id = rules.companion {
                    Text(name(id)).lineLimit(2)
                    Spacer()
                    Button("Remove") { rules.companion = nil }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Divider()
            HStack {
                if let reason { Label(reason, systemImage: "eye.fill") }
                Spacer()
                Button("Done") { editing = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 450)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ id: String) -> String {
        let running = apps.running.first { $0.bundleID == id }
        guard let url = running?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else { return "\(id) (not installed)" }
        return url.deletingPathExtension().lastPathComponent
    }

    private func choose() {
        error = nil
        let panel = NSOpenPanel()
        panel.directoryURL = URL.applicationDirectory
        panel.allowedContentTypes = [.applicationBundle]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let id = Bundle(url: url)?.bundleIdentifier, ShowRules.isValidCompanionID(id),
              id.lowercased() != app.id.lowercased()
        else {
            error = "Choose a different app with a bundle ID."
            return
        }
        rules.companion = id
    }
}
