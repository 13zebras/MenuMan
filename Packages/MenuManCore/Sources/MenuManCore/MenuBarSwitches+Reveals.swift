import Foundation

/// Show Everything, and the pick of one app: both show apps that stay in their lists.
public extension MenuBarSwitches {
    func setShowingEverything(_ show: Bool) {
        guard show != isShowingEverything else { return }
        failedToggle = false
        // Catch a pending switch-on before revealing apps, but never undo a pending switch-off on the way out.
        if show { switchesChanged() }
        isShowingEverything = show
        if !show { switchesChanged() }
        // On the way out, the call above can already have tried the hide, and failed.
        if !applyWithRetry(afterFailedWrite: !show && writeFailed) {
            isShowingEverything = !show
            failedToggle = true
            // A write that worked in part leaves switches of both modes.
            applyLists()
            if updateProblem != nil {
                listsWin = true
                // The next report tries once more.
                stuck = nil
            }
            // A problem with reading stays, for the warning and the permissions.
            if updateProblem == .writeFailed {
                updateProblem = nil
                writeFailed = false
            }
        }
    }

    func retry() {
        recheckIcons()
        applyLists()
        // Without access, the toggle would only say that it worked.
        if failedToggle, updateProblem == nil { setShowingEverything(!isShowingEverything) }
    }
}

extension MenuBarSwitches {
    /// The lists stay intact. On relaunch there's no active pick, so the lists hide the icon again.
    func showForPick(_ id: String) -> Bool {
        endPick()
        switchesChanged()
        // A module has its own setting, so a problem with the switches doesn't concern it.
        let isModule = AppleItem.isModule(id)
        guard group(of: id) == .hidden, isOn(id) != nil, isModule || updateProblem == nil else { return false }
        failedToggle = false
        picked = id
        pressIsPending = true
        applyWithRetry()
        guard isModule || updateProblem == nil, isOn(id) == true, picked == id else {
            endPick()
            return false
        }
        return true
    }

    func endPick() {
        guard picked != nil else { return }
        switchesChanged()
        clearPick()
        applyWithRetry()
    }

    func temporarilyShown(_ id: String) -> Bool {
        isShowingEverything || id == picked || (matches[id] != nil && !dismissed.contains(id) && hidden.contains(id))
    }

    func clearPick() {
        picked = nil
        matches = conditions.matches(showRules, keeping: matches, now: .now)
        dismissed.formIntersection(matches.keys)
    }

    /// - Returns: False if a write failed, and the retry didn't make up for it, also when it couldn't read.
    @discardableResult
    func applyWithRetry(afterFailedWrite failed: Bool = false) -> Bool {
        applyLists()
        // One failure that passes must not leave a module's icon in the menu bar.
        if modulesFailed { applyModules() }
        guard failed || writeFailed else { return true }
        // Another writer can overwrite a whole batch of switches.
        if writeFailed { applyLists() }
        return updateProblem == nil
    }
}
