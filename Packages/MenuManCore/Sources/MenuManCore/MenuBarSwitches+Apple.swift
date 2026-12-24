import Foundation

/// Apple's own items: see `AppleItem`.
extension MenuBarSwitches {
    /// Whether an app's switch is on, or a module shows. Nil for an app without a switch.
    func isOn(_ id: String) -> Bool? {
        guard let module = AppleItem.with(id: id)?.module else { return isAllowed[id] }
        return modules.map { (try? $0.value(of: module)) as? Int == ModuleValue.shown }
    }

    /// macOS makes no record for Apple's own apps, but it obeys one. MenuMan adds it for a listed app, and removes
    /// it when the app leaves the lists.
    func updateRecords(in apps: inout TrackedApps, hiding listed: Set<String>) {
        for id in added.subtracting(listed) { apps.remove(id) }
        found.formIntersection(listed)
        for id in listed where AppleItem.needsRecord(id) {
            if !apps.add(id) {
                if !added.contains(id) { found.insert(id) }
            } else if found.contains(id) {
                // In place of a record that is lost, with the switch as MenuMan left that one.
                apps.setAllowed(temporarilyShown(id), for: id)
            } else {
                added.insert(id)
            }
        }
    }

    /// Applies the lists to the modules, apart from the switches: a store that fails must not leave an icon of the
    /// other one in the menu bar after its pick.
    func applyModules() {
        modulesFailed = !applyModules(hiding: Set(hidden + alwaysHidden).filter(canHide))
    }

    /// Hides the listed modules, and gives every other one the setting it had before MenuMan changed it.
    /// - Returns: False if a setting couldn't be read or written. Its old value is then kept for the next attempt.
    func applyModules(hiding listed: Set<String>) -> Bool {
        guard let modules else { return true }
        var done = true
        for item in AppleItem.all {
            guard let module = item.module else { continue }
            do {
                if listed.contains(item.id) {
                    try hide(module, of: item.id, in: modules)
                } else if let old = moduleValues[item.id] {
                    try modules.set(old.first, for: module)
                    moduleValues[item.id] = nil
                }
            } catch {
                done = false
            }
        }
        return done
    }

    private func hide(_ module: String, of id: String, in modules: any ModuleStore) throws {
        let current = try modules.value(of: module)
        let wanted = temporarilyShown(id) ? ModuleValue.shown : ModuleValue.hidden
        guard current as? Int != wanted else { return }
        if moduleValues[id] == nil {
            moduleValues[id] = current.map { [$0] } ?? []
            // Save before the setting changes, so a crash can't lose the original value.
            guard defaults.synchronize() else {
                moduleValues[id] = nil
                throw SwitchProblem.writeFailed
            }
        }
        // shortcut: a change in System Settings is undone at the next update, since nothing watches these
        // settings. Watch them if the user changes them while MenuMan runs.
        try modules.set(wanted, for: module)
    }
}
