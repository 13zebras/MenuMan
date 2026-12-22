import Foundation

/// What closes the hidden bar by itself. Escape, and the action that opened the bar, always close it.
public struct HiddenBarClosing: Equatable, Sendable {
    public static let secondsRange = 1 ... 60

    // At least one of these three is on, so that turning `onlyByUser` off always brings a way to close back.
    private var pick = true
    private var clickElsewhere = true
    private var timer = false
    /// While this is on, the three others are off, and can't be turned on.
    public var onlyByUser = false
    public var seconds = 10 {
        didSet { seconds = Self.inRange(seconds) }
    }

    public init() {}

    public var onPick: Bool {
        get { pick && !onlyByUser }
        set { set(\.pick, to: newValue) }
    }

    public var onClickElsewhere: Bool {
        get { clickElsewhere && !onlyByUser }
        set { set(\.clickElsewhere, to: newValue) }
    }

    public var afterSeconds: Bool {
        get { timer && !onlyByUser }
        set { set(\.timer, to: newValue) }
    }

    /// The time that the bar stays open, or nil if no time closes it.
    public var delay: Duration? {
        afterSeconds ? .seconds(seconds) : nil
    }

    /// With all three off, only the user closes the bar. So the last one stays on, and `onlyByUser` covers it.
    private mutating func set(_ choice: WritableKeyPath<Self, Bool>, to isOn: Bool) {
        guard !onlyByUser else { return }
        self[keyPath: choice] = isOn
        if !pick, !clickElsewhere, !timer {
            self[keyPath: choice] = true
            onlyByUser = true
        }
    }

    private static func inRange(_ seconds: Int) -> Int {
        min(max(seconds, secondsRange.lowerBound), secondsRange.upperBound)
    }

    /// For `UserDefaults`.
    var dictionary: [String: Any] {
        ["pick": pick, "clickElsewhere": clickElsewhere, "timer": timer, "onlyByUser": onlyByUser, "seconds": seconds]
    }

    init(dictionary: [String: Any]?) {
        let saved = (
            dictionary?["pick"] as? Bool ?? pick, dictionary?["clickElsewhere"] as? Bool ?? clickElsewhere,
            dictionary?["timer"] as? Bool ?? timer,
        )
        // A file edited by hand can have all three off.
        if saved.0 || saved.1 || saved.2 { (pick, clickElsewhere, timer) = saved }
        onlyByUser = dictionary?["onlyByUser"] as? Bool ?? onlyByUser
        seconds = Self.inRange(dictionary?["seconds"] as? Int ?? seconds)
    }
}

/// For a settings file. It holds the three as they are kept under `onlyByUser`, so that they come back with it off.
extension HiddenBarClosing: Codable {
    private enum CodingKeys: String, CodingKey {
        case pick = "onPick", clickElsewhere = "onClickElsewhere", timer = "afterSeconds", onlyByUser, seconds
    }

    /// Unlike saved values, values that make no sense are an error here: a file must not change into something else.
    public init(from decoder: any Decoder) throws {
        let file = try decoder.container(keyedBy: CodingKeys.self)
        pick = try file.decodeIfPresent(Bool.self, forKey: .pick) ?? pick
        clickElsewhere = try file.decodeIfPresent(Bool.self, forKey: .clickElsewhere) ?? clickElsewhere
        timer = try file.decodeIfPresent(Bool.self, forKey: .timer) ?? timer
        onlyByUser = try file.decodeIfPresent(Bool.self, forKey: .onlyByUser) ?? onlyByUser
        let seconds = try file.decodeIfPresent(Int.self, forKey: .seconds) ?? seconds
        guard pick || clickElsewhere || timer else {
            throw SettingsFileError("One of “onPick”, “onClickElsewhere”, and “afterSeconds” must be true.")
        }
        guard Self.secondsRange.contains(seconds) else {
            throw SettingsFileError(
                "“seconds” must be from \(Self.secondsRange.lowerBound) to \(Self.secondsRange.upperBound).",
            )
        }
        self.seconds = seconds
    }
}
