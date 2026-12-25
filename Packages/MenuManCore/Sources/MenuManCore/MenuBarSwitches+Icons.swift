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
        toLeave = toLeave.filter { off.contains($0.key) }
        for id in off.subtracting(knownOff) {
            queueIcon(id)
        }
        knownOff = off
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

    private func queueIcon(_ id: String) {
        iconTurn += 1
        toLeave[id] = (now() + iconTiming.limit, iconTurn)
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
                    guard toLeave[id]?.turn == queued.turn else { continue }
                    if shown == false {
                        toLeave[id] = nil
                        iconsStayed.remove(id)
                        iconsUnknown.remove(id)
                    } else if start >= queued.deadline {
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
                }
            }
            self?.iconCheck = nil
        }
    }

    static func name(_ bundleID: String) -> String {
        AppleItem.with(id: bundleID)?.name
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(MenuBarApps.displayName)
            ?? bundleID
    }
}
