import AppKit
import os

/// A reread of the switches asks the place that took the write, and macOS can save a switch that the menu bar never
/// hears of (13Z-1026). Only the menu bar tells. Only switch-offs are checked: a full menu bar can leave out an icon
/// that is switched on.
extension MenuBarSwitches {
    /// Takes in the switches as read: the icon of an app whose switch went off must leave the menu bar.
    func noteSwitches(_ isAllowed: [String: Bool]) {
        guard icons != nil else { return }
        // Apple's items aren't apps with an icon of their own.
        let off = Set(isAllowed.filter { !$0.value && !$0.key.hasPrefix("com.apple.") }.keys)
        let deadline = now() + iconTiming.limit
        toLeave = toLeave.filter { off.contains($0.key) }
        for id in off.subtracting(knownOff) {
            toLeave[id] = deadline
        }
        knownOff = off
        if !iconsStayed.isSubset(of: off) { iconsStayed.formIntersection(off) }
        checkIcons()
    }

    /// Checks the icons that stayed once more.
    func recheckIcons() {
        let deadline = now() + iconTiming.limit
        for id in iconsStayed {
            toLeave[id] = deadline
        }
        iconsStayed = []
        checkIcons()
    }

    private func checkIcons() {
        guard let icons, iconCheck == nil, !toLeave.isEmpty else { return }
        iconCheck = Task { [weak self, iconTiming] in
            while await (try? Task.sleep(for: iconTiming.every)) != nil, let self, !toLeave.isEmpty {
                let ids = Set(toLeave.keys)
                let shown = await icons.iconsShown(of: ids)
                // After the read, so that the time it took counts.
                let time = now()
                for id in ids {
                    // It may have been switched on in the meantime.
                    guard let deadline = toLeave[id] else { continue }
                    if shown[id] == false {
                        toLeave[id] = nil
                    } else if time >= deadline {
                        toLeave[id] = nil
                        // An icon that Accessibility couldn't read to the end gives no reason to warn.
                        guard shown[id] == true else { continue }
                        iconsStayed.insert(id)
                        let app = LogDetail.text([id])
                        log.error("Icon still shown after its switch went off: \(app, privacy: .public)")
                    }
                }
            }
            self?.iconCheck = nil
        }
    }

    static func name(_ bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(MenuBarApps.displayName) ?? bundleID
    }
}
