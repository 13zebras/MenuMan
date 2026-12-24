import Foundation

/// Apple's own items: see `AppleItem`.
extension MenuBarSwitches {
    /// Whether an app's switch is on, or a module shows. Nil for an app without a switch.
    func isOn(_ id: String) -> Bool? {
        guard let module = AppleItem.with(id: id)?.module else { return isAllowed[id] }
        return modules.map { $0.value(of: module) as? Int == ModuleValue.shown }
    }

    /// macOS makes no record for Apple's own apps, but it obeys one. MenuMan adds it for a listed app, and removes
    /// it when the app leaves the lists.
    func updateRecords(in apps: inout TrackedApps, hiding listed: Set<String>) {
        for id in added.subtracting(listed) { apps.remove(id) }
        for id in listed where AppleItem.needsRecord(id) && apps.isAllowed[id] == nil {
            apps.add(id)
            added.insert(id)
        }
    }

    /// Hides the listed modules, and gives every other one the setting it had before MenuMan changed it.
    func applyModules(hiding listed: Set<String>) {
        guard let modules else { return }
        for item in AppleItem.all {
            guard let module = item.module else { continue }
            guard listed.contains(item.id) else {
                if let old = moduleValues[item.id] {
                    modules.set(old.first, for: module)
                    moduleValues[item.id] = nil
                }
                continue
            }
            let current = modules.value(of: module)
            let wanted = temporarilyShown(item.id) ? ModuleValue.shown : ModuleValue.hidden
            guard current as? Int != wanted else { continue }
            if moduleValues[item.id] == nil {
                moduleValues[item.id] = current.map { [$0] } ?? []
                // Save before the setting changes, so a crash can't lose the original value.
                guard defaults.synchronize() else {
                    moduleValues[item.id] = nil
                    continue
                }
            }
            // shortcut: a change in System Settings is undone at the next update, since nothing watches these
            // settings. Watch them if the user changes them while MenuMan runs.
            modules.set(wanted, for: module)
        }
    }
}
