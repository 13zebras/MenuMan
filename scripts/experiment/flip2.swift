// Flip one app's "Allow in Menu Bar" switch through the group container's own preferences
// domain, the one Control Center observes. usage: mmflip2 <bundle id> <on|off|read>
import Foundation

@_silgen_name("_CFPreferencesCopyValueWithContainer")
func copyValue(_ key: CFString, _ app: CFString, _ user: CFString, _ host: CFString, _ container: CFString) -> CFPropertyList?

@_silgen_name("_CFPreferencesSetValueWithContainer")
func setValue(_ key: CFString, _ value: CFPropertyList?, _ app: CFString, _ user: CFString, _ host: CFString, _ container: CFString)

@_silgen_name("_CFPreferencesSynchronizeWithContainer")
func synchronize(_ app: CFString, _ user: CFString, _ host: CFString, _ container: CFString) -> Bool

let bundle = CommandLine.arguments[1]
let action = CommandLine.arguments[2]
let app = "group.com.apple.controlcenter" as CFString
let container = (NSHomeDirectory() + "/Library/Group Containers/group.com.apple.controlcenter") as CFString
let key = "trackedApplications" as CFString
let user = kCFPreferencesCurrentUser, host = kCFPreferencesAnyHost

guard let data = copyValue(key, app, user, host, container) as? Data,
      var tracked = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
else {
    print("cannot read trackedApplications through the container domain")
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
setValue(key, out as CFData, app, user, host, container)
print("synchronized =", synchronize(app, user, host, container))
