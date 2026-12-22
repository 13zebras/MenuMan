import Foundation

extension MenuBarSwitches {
    /// Where MenuMan saves its lists, and what it must still do to the switches.
    enum Keys {
        static let rules = "showRules"
        static let hidden = "hiddenApps"
        static let alwaysHidden = "alwaysHiddenApps"
        static let toTurnOn = "appsToTurnOn"
        static let sorted = "sortedApps"
        static let toTurnOff = "appsToTurnOff"
        static let waitingToShow = "appsWaitingToShow"
    }
}

public extension MenuBarSwitches {
    enum Group: CaseIterable, Sendable { case visible, hidden, alwaysHidden }

    /// Stops noticing outside changes until `applyLists()`. For sleep, so that the lists win after it.
    func pause() {
        endPick()
        store.stopWatching()
        // What changes during the sleep is no decision of the user.
        listsWin = true
    }

    func group(of bundleID: String) -> Group {
        if hidden.contains(bundleID) { return .hidden }
        return alwaysHidden.contains(bundleID) ? .alwaysHidden : .visible
    }

    /// Whether macOS has no switch for an app. After an update that failed, nobody knows: it may not have read the
    /// switches, or not have taken in what it read.
    internal func hasNoSwitch(_ bundleID: String) -> Bool {
        isAllowed[bundleID] == nil && problem == nil
    }

    /// Whether an app may be in Hidden or Always Hidden. Control Center also shows the recording and microphone
    /// indicators, and MenuMan's own icon opens the hidden bar.
    nonisolated static func canHide(_ bundleID: String, ownBundleID: String?) -> Bool {
        let id = bundleID.lowercased()
        return !id.isEmpty && id != ownBundleID?.lowercased() && !id.hasPrefix("com.apple.controlcenter")
            && id != "com.apple.systemuiserver"
    }

    internal func canHide(_ bundleID: String) -> Bool {
        Self.canHide(bundleID, ownBundleID: ownBundleID)
    }
}
