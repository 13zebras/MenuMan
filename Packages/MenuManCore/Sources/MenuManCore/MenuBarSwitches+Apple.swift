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
                    // The user's own change since then stays.
                    if try !isOutsideChange(modules.setting(of: module), of: item.id) {
                        try set(old.first, for: module, of: item.id, in: modules)
                    }
                    moduleValues[item.id] = nil
                    knownModules[item.id] = nil
                } else {
                    knownModules[item.id] = nil
                }
            } catch {
                done = false
            }
        }
        return done
    }

    private func hide(_ module: String, of id: String, in modules: any ModuleStore) throws {
        let current = try modules.setting(of: module)
        let wanted = temporarilyShown(id) ? ModuleValue.shown : ModuleValue.hidden
        let isWanted = current.first as? Int == wanted
        let old = moduleValues[id]
        // The user's own change is now what a quit puts back.
        if isOutsideChange(current, of: id) || (old == nil && !isWanted) {
            moduleValues[id] = current
            // Save before the setting changes, so a crash can't lose the original value.
            guard defaults.synchronize() else {
                moduleValues[id] = old
                throw SwitchProblem.writeFailed
            }
        }
        if isWanted {
            knownModules[id] = current
        } else {
            try set(wanted, for: module, of: id, in: modules)
        }
    }

    private func set(_ value: Any?, for module: String, of id: String, in modules: any ModuleStore) throws {
        // Also after a write that failed: what it left behind is no outside change.
        defer { knownModules[id] = try? modules.setting(of: module) }
        try modules.set(value, for: module)
    }

    private func isOutsideChange(_ current: [Any], of id: String) -> Bool {
        knownModules[id].map { $0 as NSArray != current as NSArray } ?? false
    }

    /// Does for the modules what `takeOutsideChanges` does for the switches. `applyModules` must follow.
    /// - Returns: Whether something else changed a module's setting.
    func takeOutsideModuleChanges() -> Bool {
        guard let modules else { return false }
        var isChanged = false
        for (id, known) in knownModules {
            guard let module = AppleItem.with(id: id)?.module, let current = try? modules.setting(of: module),
                  isOutsideChange(current, of: id) else { continue }
            isChanged = true
            switch (ModuleValue.hides(known.first), ModuleValue.hides(current.first)) {
            case (true, false):
                if !temporarilyShown(id) { hidden.removeAll { $0 == id } }
            case (false, true):
                if picked == id { clearPick() }
                if matches[id] != nil { dismissed.insert(id) }
            default: break
            }
        }
        return isChanged
    }
}

private extension ModuleStore {
    /// As `moduleValues` keeps it: empty if there is none.
    func setting(of module: String) throws -> [Any] {
        try value(of: module).map { [$0] } ?? []
    }
}
