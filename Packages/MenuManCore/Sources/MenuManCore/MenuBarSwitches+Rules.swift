import Foundation

public extension MenuBarSwitches {
    func setRules(_ rules: ShowRules, for id: String) {
        guard hidden.contains(id) else { return }
        showRules[id] = rules == ShowRules() ? nil : rules
        updateRules(conditions)
    }

    func showReason(for id: String) -> ShowReason? {
        guard !isShowingEverything, picked != id, !dismissed.contains(id), isAllowed[id] == true else { return nil }
        return matches[id]
    }

    func updateRules(_ conditions: RuleConditions, now: Date = .now, resuming: Bool = false) {
        self.conditions = conditions
        let next = conditions.matches(showRules, keeping: matches, now: now)
        // Moving another icon can shift the target of the press. Only expire dismissals until the menu is open.
        if picked != nil, pressIsPending {
            for id in dismissed where next[id] == nil { matches[id] = nil }
            dismissed.formIntersection(next.keys)
            return
        }
        dismissed.formIntersection(next.keys)
        if resuming {
            matches = next
            applyWithRetry()
            return
        }
        let continuing = matches.filter { next[$0.key] != nil }
        guard continuing.count != matches.count || continuing.count != next.count else {
            if matches != next { matches = next }
            return
        }
        // End old reveals before reading outside changes. A pending switch-on can remove an app from Hidden.
        matches = continuing
        switchesChanged()
        matches = next.filter { hidden.contains($0.key) }
        applyWithRetry()
    }
}

extension MenuBarSwitches {
    /// The press is over once the picked app's menu is open, however long it stays open.
    func pickOpened() {
        guard picked != nil, pressIsPending else { return }
        pressIsPending = false
        updateRules(conditions)
    }
}
