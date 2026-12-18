import Foundation

/// How the Mac tries a device it cannot reach.
///
/// The Mac does not keep trying a device that is gone. A short burst of
/// tries covers a link that dropped for a moment, and a device that is
/// really gone is left alone. The way back to it is then the user's
/// Reconnect action, or the device announcing itself again.
public enum ReconnectPolicy {
    /// The waits between the tries, in seconds.
    ///
    /// The first try comes a second after the link drops. Then it waits
    /// longer each time, up to half a minute.
    public static let delays: [TimeInterval] = [1, 2, 4, 8, 16, 30]

    /// How many tries the Mac makes on its own.
    ///
    /// Three tries, a second apart and then a little further out, are
    /// enough for a link that dropped for a moment.
    public static let maximumAutomaticTries = 3

    /// The wait before the next try, or nil when the tries are spent.
    ///
    /// The count is how many tries have already been made.
    public static func delay(afterTries tries: Int) -> TimeInterval? {
        guard tries < maximumAutomaticTries else { return nil }
        return delays[min(tries, delays.count - 1)]
    }
}
