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
