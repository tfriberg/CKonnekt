import Foundation

/// What a text bubble says about the text getting there.
///
/// The phone never says that a text did not go out. KDE Connect Android has
/// a "notify the other end" note in its send path, and the only sign of a
/// sent text is the echo of the phone's own records. A text that waits for
/// that echo forever would look like it was still going out, so a text that
/// has waited long enough is called failed, and the user can send it again.
public enum SmsDelivery: String, Sendable {
    /// On its way to the phone.
    case sending = "sending"
    /// The phone has the text.
    case sent = "sent"
    /// The text never reached the phone.
    case failed = "failed"

    /// How long a text may wait for the phone before it is called failed.
    ///
    /// The phone answers with the echo of its own records within a second or
    /// two when the text went out. Half a minute is long enough for a phone
    /// on a slow line, and short enough that a text that is never echoed does
    /// not look like it is still on its way.
    public static let timeout: TimeInterval = 30

    /// The state a text should show now.
    ///
    /// - Parameters:
    ///   - now: the state the text has now
    ///   - waited: how long the text has been on its way, in seconds
    ///   - confirmed: the phone has the text
    /// - Returns: the state to show
    public static func state(now: String, waited: TimeInterval, confirmed: Bool) -> String {
        guard let current = SmsDelivery(rawValue: now) else { return now }
        switch current {
        case .sent, .failed:
            // A state that is settled stays settled.
            return current.rawValue
        case .sending:
            if confirmed { return SmsDelivery.sent.rawValue }
            if waited >= timeout { return SmsDelivery.failed.rawValue }
            return current.rawValue
        }
    }

    /// True when the text is still waiting for the phone.
    public static func isWaiting(_ state: String) -> Bool {
        state == SmsDelivery.sending.rawValue
    }
}
