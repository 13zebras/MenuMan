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
            // Also before a write: an app switched on elsewhere that the write turns off again is a new switch-off.
            noteSwitches(before)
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
                noteSwitches(now)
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
        } catch {
            let problem = error as? SwitchProblem ?? .writeFailed
            if problem == .writeFailed { writeFailed = true }
            log.error("\(problem.localizedDescription, privacy: .public)")
            updateProblem = problem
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
