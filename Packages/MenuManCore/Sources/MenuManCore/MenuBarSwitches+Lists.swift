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
    func group(of bundleID: String) -> Group {
        if hidden.contains(bundleID) { return .hidden }
        return alwaysHidden.contains(bundleID) ? .alwaysHidden : .visible
    }
}
