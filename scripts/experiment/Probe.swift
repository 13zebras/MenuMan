// MenuMan experiment: a tiny app that asks for the Control Center app list file once, then
// flips an app's "Allow in Menu Bar" switch whenever /tmp/mm-cmd says "<bundle id> on|off".
import AppKit

let home = NSHomeDirectory()
let domain = home + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter"
let key = "trackedApplications" as CFString
let commandFile = "/tmp/mm-cmd"
let logFile = "/tmp/mm-app.log"

func log(_ text: String) {
    let line = String(format: "%.3f ", Date().timeIntervalSince1970) + text + "\n"
    if let handle = FileHandle(forWritingAtPath: logFile) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        handle.closeFile()
    } else {
        FileManager.default.createFile(atPath: logFile, contents: Data(line.utf8))
    }
}

func flip(_ bundle: String, _ action: String) {
    let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost
    CFPreferencesSynchronize(domain as CFString, user, host)
    guard let data = CFPreferencesCopyValue(key, domain as CFString, user, host) as? Data,
          var tracked = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [[String: Any]]
    else { return log("cannot read trackedApplications") }

    // Flat [key, value, key, value, ...]
    for index in stride(from: 0, to: tracked.count - 1, by: 2) {
        let entry = tracked[index]["bundle"] as? [String: Any]
        guard entry?["_0"] as? String == bundle else { continue }
        let was = tracked[index + 1]["isAllowed"] ?? "nil"
        if action == "read" { return log("\(bundle) isAllowed = \(was)") }
        tracked[index + 1]["isAllowed"] = (action == "on")
        guard let out = try? PropertyListSerialization.data(fromPropertyList: tracked, format: .binary, options: 0)
        else { return log("cannot encode") }
        CFPreferencesSetValue(key, out as CFData, domain as CFString, user, host)
        let ok = CFPreferencesSynchronize(domain as CFString, user, host)
        return log("\(bundle) was \(was), set \(action), synchronized \(ok)")
    }
    log("\(bundle) is not in trackedApplications")
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)

if CommandLine.arguments.contains("--no-panel") {
    log("started without the panel (relying on Full Disk Access)")
} else {
    let panel = NSOpenPanel()
    panel.message = "MenuMan experiment: select group.com.apple.controlcenter.plist and click Open."
    panel.directoryURL = URL(fileURLWithPath: domain + ".plist")
    panel.showsHiddenFiles = true
    panel.canChooseDirectories = false
    log("showing panel")
    guard panel.runModal() == .OK, let url = panel.url else {
        log("panel cancelled")
        exit(1)
    }
    log("picked \(url.path), scoped access \(url.startAccessingSecurityScopedResource())")
}

Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
    guard let command = try? String(contentsOfFile: commandFile, encoding: .utf8) else { return }
    try? FileManager.default.removeItem(atPath: commandFile)
    let parts = command.split(separator: " ").map(String.init)
    if parts.first == "quit" { exit(0) }
    if parts.count == 2 { flip(parts[0], parts[1]) }
}
app.run()
