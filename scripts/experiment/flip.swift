// Flip one app's "Allow in Menu Bar" switch through CFPreferences, using the file's path
// (without ".plist") as the domain. usage: mmflip <bundle id> <on|off|read>
import Foundation

let bundle = CommandLine.arguments[1]
let action = CommandLine.arguments[2]
let domain = (NSHomeDirectory()
    + "/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter") as CFString
let key = "trackedApplications" as CFString

guard let data = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data,
      var tracked = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
else {
    print("cannot read trackedApplications through CFPreferences")
    exit(1)
}

// Flat [key, value, key, value, ...]
var found = false
for index in stride(from: 0, to: tracked.count - 1, by: 2) {
    let entry = tracked[index]["bundle"] as? [String: Any]
    if entry?["_0"] as? String == bundle {
        print("isAllowed =", tracked[index + 1]["isAllowed"] ?? "nil")
        if action != "read" { tracked[index + 1]["isAllowed"] = (action == "on") }
        found = true
    }
}
guard found else {
    print("\(bundle) is not in trackedApplications")
    exit(1)
}
if action == "read" { exit(0) }

let out = try PropertyListSerialization.data(fromPropertyList: tracked, format: .binary, options: 0)
CFPreferencesSetValue(key, out as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
print("synchronized =", CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost))
