import Foundation

public struct ShowRules: Codable, Equatable, Sendable {
    public enum Power: String, Codable, Sendable {
        case battery, external
    }

    public static let secondsRange = 1 ... 60
    public var frontmost = false
    public var launchSeconds: Int?
    public var power: Power?
    public var companion: String?

    public init() {}

    /// These rules without what can't apply to the app. Nil if none is left.
    func supported(for id: String) -> ShowRules? {
        var rules = self
        // Control Center is never in front for one of its modules.
        if AppleItem.isModule(id) { rules.frontmost = false }
        return rules == ShowRules() ? nil : rules
    }

    public static func isValidCompanionID(_ id: String) -> Bool {
        !id.isEmpty && !id.contains(where: \.isWhitespace)
    }

    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        frontmost = try file.decodeIfPresent(Bool.self, forKey: .frontmost) ?? false
        launchSeconds = try file.decodeIfPresent(Int.self, forKey: .launchSeconds)
        power = try file.decodeIfPresent(Power.self, forKey: .power)
        companion = try file.decodeIfPresent(String.self, forKey: .companion)
        if let launchSeconds, !Self.secondsRange.contains(launchSeconds) {
            throw SettingsFileError("“launchSeconds” must be from 1 to 60.")
        }
        if let companion, !Self.isValidCompanionID(companion) {
            throw SettingsFileError("“companion” must be an app’s bundle ID.")
        }
        guard self != Self() else { throw SettingsFileError("An app’s show rules can’t be empty.") }
    }
}

public enum ShowReason: Equatable, Sendable {
    case frontmost, launched, battery, external, companion(String), menuOpen
}

public struct RuleConditions: Sendable {
    public var frontmost: String?
    public var power: ShowRules.Power?
    /// Most recent launch of each running app.
    public var running: [String: Date] = [:]
    public var openMenus: Set<String> = []

    public init() {}

    func matches(
        _ rules: [String: ShowRules], keeping previous: [String: ShowReason], now: Date,
    ) -> [String: ShowReason] {
        var result: [String: ShowReason] = [:]
        for (id, rule) in rules {
            result[id] = reason(for: id, rules: rule, now: now)
        }
        for id in openMenus where previous[id] != nil && result[id] == nil {
            result[id] = .menuOpen
        }
        return result
    }

    private func reason(for id: String, rules: ShowRules, now: Date) -> ShowReason? {
        // Control Center runs its modules. It is never in front for one of them.
        guard let launch = running[AppleItem.owner(of: id)] else { return nil }
        if rules.frontmost, frontmost == id { return .frontmost }
        if let seconds = rules.launchSeconds, launch.addingTimeInterval(Double(seconds)) > now { return .launched }
        if let power, power == rules.power { return power == .battery ? .battery : .external }
        if let other = rules.companion, running[other] != nil { return .companion(other) }
        return nil
    }

    public func nextExpiry(for rules: [String: ShowRules], now: Date) -> Date? {
        rules.compactMap { id, rule -> Date? in
            guard let seconds = rule.launchSeconds, let launch = running[AppleItem.owner(of: id)] else { return nil }
            let expiry = launch.addingTimeInterval(Double(seconds))
            return expiry > now ? expiry : nil
        }.min()
    }
}
