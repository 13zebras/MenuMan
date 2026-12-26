import AppKit
import os

/// A reread of the switches asks the place that took the write, and macOS can save a switch that the menu bar never
/// hears of (13Z-1026). Only the menu bar tells. Only switch-offs are checked: a full menu bar can leave out an icon
/// that is switched on.
extension MenuBarSwitches {
    /// Takes in the switches as read: the icon of an app whose switch went off must leave the menu bar.
    func noteSwitches(_ isAllowed: [String: Bool]) {
        guard icons != nil else { return }
        let off = Set(isAllowed.filter { id, allowed in
            !allowed && (!id.hasPrefix("com.apple.") || AppleItem.needsRecord(id))
        }.keys)
        let managedOff = Set(hidden + alwaysHidden).intersection(off)
        toLeave = toLeave.filter { off.contains($0.key) }
        for id in off.subtracting(knownOff).union(managedOff.subtracting(knownManagedOff)) {
            queueIcon(id)
        }
        knownOff = off
        knownManagedOff = managedOff
        if !Set(checkedLocations.keys).isSubset(of: off) {
            checkedLocations = checkedLocations.filter { off.contains($0.key) }
        }
        if !iconsStayed.isSubset(of: off) { iconsStayed.formIntersection(off) }
        if !iconsUnknown.isSubset(of: off) { iconsUnknown.formIntersection(off) }
        checkIcons()
    }

    /// Checks once more the icons that stayed, or couldn't be read. Their warning stays until a read tells.
    func recheckIcons() {
        for id in iconsStayed.union(iconsUnknown) {
            queueIcon(id)
        }
        checkIcons()
    }

    private func queueIcon(_ id: String, repaired: Bool = false) {
        iconTurn += 1
        toLeave[id] = PendingIconCheck(deadline: now() + iconTiming.limit, turn: iconTurn, repaired: repaired)
    }

    private func checkIcons() {
        guard let icons, iconCheck == nil, !toLeave.isEmpty else { return }
        iconCheck = Task { [weak self, iconTiming] in
            while await (try? Task.sleep(for: iconTiming.every)) != nil, let self, !toLeave.isEmpty {
                // One at a time, so that each read has its own time, and a slow one leaves the others' as they are.
                for id in toLeave.keys.sorted() {
                    guard let queued = toLeave[id] else { continue }
                    // Before the read: only one that starts after the deadline tells what the icon did by then.
                    let start = now()
                    let shown = await icons.iconsShown(of: [id])[id]
                    // Switched on, or switched off again, during the read.
                    guard !Task.isCancelled, toLeave[id]?.turn == queued.turn else { continue }
                    if shown == false {
                        iconDidHide(id, repaired: queued.repaired)
                    } else if start >= queued.deadline {
                        await finishIconCheck(id, shown: shown, turn: queued.turn)
                    }
                }
            }
            self?.iconCheck = nil
        }
    }

    private func iconDidHide(_ id: String, repaired: Bool) {
        toLeave[id] = nil
        iconsStayed.remove(id)
        iconsUnknown.remove(id)
        if repaired {
            let app = LogDetail.text([id])
            log.notice("Icon hidden after repairing its menu item location: \(app, privacy: .public)")
        }
    }

    private func finishIconCheck(_ id: String, shown: Bool?, turn: Int) async {
        if shown == true, let locations = icons as? any IconLocationCheck, canRepairLocation(of: id) {
            let result = await locations.locationOfShownIcon(of: id)
            guard !Task.isCancelled, toLeave[id]?.turn == turn else { return }
            if case .absent = result {
                iconDidHide(id, repaired: false)
                return
            }
            let location: MenuItemLocation? = if case let .located(location) = result { location } else { nil }
            if canRepairLocation(of: id), repairLocation(location, for: id) {
                // The earlier read predates the repair. Wait for a new read before reporting what the icon did.
                iconsStayed.remove(id)
                iconsUnknown.remove(id)
                queueIcon(id, repaired: true)
                return
            }
        }
        toLeave[id] = nil
        let app = LogDetail.text([id])
        if shown == true {
            iconsStayed.insert(id)
            iconsUnknown.remove(id)
            log.error("Icon still shown after its switch went off: \(app, privacy: .public)")
        } else if !iconsStayed.contains(id) {
            // An icon seen before stays the stronger news.
            iconsUnknown.insert(id)
            log.error("Icon unreadable after its switch went off: \(app, privacy: .public)")
        }
    }

    private func canRepairLocation(of id: String) -> Bool {
        checkedLocations[id] == nil && !id.hasPrefix("com.apple.") && group(of: id) != .visible && !temporarilyShown(id)
    }

    /// A location change leaves the switch and all of MenuMan's restore notes alone.
    private func repairLocation(_ location: MenuItemLocation?, for id: String) -> Bool {
        let app = LogDetail.text([id])
        checkedLocations[id] = []
        do {
            var data = try store.read()
            for _ in 0 ..< 3 {
                var apps = try TrackedApps(data: data)
                guard apps.isAllowed[id] == false, let existing = apps.menuItemLocations(for: id) else { return false }
                if let location, existing.contains(location) { return false }
                checkedLocations[id] = existing.compactMap(\.binaryPath)
                guard let location, apps.append(location, for: id) else { return false }
                // The preferences write replaces the whole list. Start over if anything changed since the read.
                let edited = try apps.data()
                let fresh = try store.read()
                if fresh == data {
                    try store.write(edited)
                    log.notice("Appended menu item location for \(app, privacy: .public)")
                    return true
                }
                data = fresh
            }
        } catch {
            let failure = error.localizedDescription
            log
                .error(
                    "Couldn't repair the menu item location for \(app, privacy: .public): \(failure, privacy: .public)",
                )
        }
        return false
    }

    static func name(_ bundleID: String) -> String {
        AppleItem.with(id: bundleID)?.name
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(MenuBarApps.displayName)
            ?? bundleID
    }
}
