import Foundation
import os

/// Every change to the switches goes through `update`, which checks what macOS made of it.
extension MenuBarSwitches {
    /// Reads the switches, and lets `change` edit them, on the data that a write can start from.
    /// - Returns: The edited switches, and what they were at the last read.
    private func edited(
        by change: (inout TrackedApps) throws -> Void,
    ) throws -> (apps: TrackedApps, before: [String: Bool]) {
        var data = try store.read()
        var apps = try TrackedApps(data: data)
        var before = apps.isAllowed
        // Whatever reads first, the lists must not undo an outside change to a switch written without a check.
        if unchecked, !listsWin { takeOutsideChanges(from: before) }
        unchecked = false
        let recorded = (toTurnOn, toTurnOff, added)
        // Until something is written, there is no more to restore than before.
        let forgetStaged = { [self] in
            toTurnOn.formIntersection(recorded.0)
            toTurnOff.formIntersection(recorded.1)
            added.formIntersection(recorded.2)
        }
        do {
            try change(&apps)
            // A write replaces the records of every app. One made from an old read would undo what macOS did since.
            for attempt in 1 ... 3 {
                guard apps.isAllowed != before, case let latest = try store.read(), latest != data else { break }
                forgetStaged()
                // What differs from the read before is an outside change, as after a report.
                isAllowed = before
                data = latest
                apps = try TrackedApps(data: data)
                before = apps.isAllowed
                if !listsWin { takeOutsideChanges(from: before) }
                // Only after the last read is taken in too: a retry reads again, and would undo its change.
                guard attempt < 3 else { throw SwitchProblem.writeFailed }
                try change(&apps)
            }
        } catch {
            forgetStaged()
            throw error
        }
        return (apps, before)
    }

    /// Reads the switches, lets `change` edit them, and saves them if they differ.
    func update(_ change: (inout TrackedApps) throws -> Void) {
        stuck = nil
        writeFailed = false
        do {
            let (apps, before) = try edited(by: change)
            isAllowed = before
            let wanted = apps.isAllowed
            guard wanted != before else {
                forgetRestored(before)
                listsWin = false
                updateProblem = nil
                return
            }
            let saved = Result { try store.write(apps.data()) }
            if case .failure = saved { writeFailed = true }
            let now: [String: Bool]
            do {
                now = try TrackedApps(data: store.read()).isAllowed
            } catch {
                // Whatever a write that failed did to a switch, the user didn't do it.
                if case .failure = saved { listsWin = true }
                // That failure says more than its check: the write is tried again, and a toggle rolls back.
                try saved.get()
                // An outside change is now one that differs from what was written.
                isAllowed = wanted
                unchecked = true
                throw error
            }
            let changed = wanted.filter { before[$0.key] != $0.value }
            // A record that MenuMan removes is in neither.
            let removed = before.keys.filter { wanted[$0] == nil }
            let applied = changed.allSatisfy { now[$0.key] == $0.value } && removed.allSatisfy { now[$0] == nil }
            forgetRestored(now)
            // Another app that differs from `wanted` was changed by something else. `switchesChanged` handles it, as
            // the user's decision. While the lists win, it is none.
            // What MenuMan tried to change is as the reread has it, also a record that it couldn't add or remove:
            // every report of a difference there would write again.
            var known = wanted
            for id in Set(changed.keys).union(removed) {
                known[id] = now[id]
            }
            isAllowed = listsWin ? now : known
            // They win until every switch is as they want it, also after a write without effect: what macOS turns on
            // next is no more the user's decision than what it turned on before.
            if now == wanted { listsWin = false }
            if !applied { stuck = now }
            try saved.get()
            guard applied else { throw SwitchProblem.writeFailed }
            log.notice("Switches changed: \(LogDetail.text(changed), privacy: .public)")
            updateProblem = nil
            checkIcons(after: changed)
        } catch {
            let problem = error as? SwitchProblem ?? .writeFailed
            if problem == .writeFailed { writeFailed = true }
            log.error("\(problem.localizedDescription, privacy: .public)")
            updateProblem = problem
        }
    }

    /// Checks that the icons of apps switched off leave the menu bar. The reread above can't tell: it asks the same
    /// place that took the write. Only switch-offs are checked: an icon that is switched on can still be left out of
    /// a full menu bar.
    private func checkIcons(after changed: [String: Bool]) {
        guard let icons else { return }
        // Apple's items aren't apps with an icon of their own.
        for (id, allowed) in changed where !id.hasPrefix("com.apple.") {
            if allowed { toLeave.remove(id) } else { toLeave.insert(id) }
        }
        iconCheck?.cancel()
        guard !toLeave.isEmpty else {
            iconsStayed = false
            return
        }
        iconCheck = Task { [weak self, iconWaits] in
            for wait in iconWaits {
                guard await (try? Task.sleep(for: wait)) != nil, let self else { return }
                let shown = await icons.iconsShown(of: toLeave)
                // A later write checks again, with what it changed too.
                guard !Task.isCancelled else { return }
                // An icon that Accessibility can't read, as of an app that quit, has nothing left to check.
                toLeave = toLeave.filter { shown[$0] == true }
                guard !toLeave.isEmpty else {
                    iconsStayed = false
                    return
                }
            }
            guard let self else { return }
            iconsStayed = true
            let stayed = LogDetail.text(toLeave)
            log.error("Icons still shown after their switch went off: \(stayed, privacy: .public)")
        }
    }

    /// Once a switch is back on, any later switch-off is a new change, even during Show Everything.
    private func forgetRestored(_ isAllowed: [String: Bool]) {
        // An app without a switch has nothing to wait for.
        waitingToShow = waitingToShow.filter { isAllowed[$0] == false }
        added = added.filter { isAllowed[$0] != nil }
        // A record that MenuMan added and removed again leaves no switch to turn on. A lost one that it found may
        // come back.
        toTurnOn = toTurnOn.filter {
            isAllowed[$0] != true && (isAllowed[$0] != nil || !AppleItem.needsRecord($0) || found.contains($0))
        }
        toTurnOff = toTurnOff.filter { isAllowed[$0] != false && group(of: $0) != .visible }
    }
}
