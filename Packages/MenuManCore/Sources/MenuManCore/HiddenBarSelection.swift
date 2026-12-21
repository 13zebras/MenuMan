/// The entry of the hidden bar that the keyboard has chosen.
public enum HiddenBarSelection {
    /// The entry that an arrow key goes to. It stops at both ends, as a menu does.
    ///
    /// - Parameters:
    ///   - index: The chosen entry, or nil when none is chosen.
    ///   - step: 1 for the next entry, and -1 for the one before.
    public static func index(after index: Int?, step: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let index else { return step > 0 ? 0 : count - 1 }
        return min(max(index + step, 0), count - 1)
    }
}
