import Foundation

/// What happened to a packet on its way to the phone.
///
/// A packet that never went out is worth knowing about: the app can say so
/// instead of leaving a bubble waiting for an answer that will never come.
public enum SendOutcome: String, Sendable, Equatable {
    /// The packet is on the wire.
    case sent = "sent"
    /// There is no phone to send it to.
    case noPhone = "no phone"
    /// The link to the phone is not ready, so the packet was dropped.
    case linkNotReady = "the link is not ready"
    /// The phone is not trusted by this Mac, so no app data was sent.
    case notPaired = "the phone is not paired"
    /// The phone said it does not take this kind of packet.
    case notSupported = "the phone does not take this kind of message"

    /// True when the packet went out.
    public var isSent: Bool { self == .sent }

    /// What the user is told when the packet did not go out.
    public var reason: String? {
        switch self {
        case .sent: return nil
        case .noPhone: return "There is no device to send it to."
        case .linkNotReady: return "The device is not connected."
        case .notPaired: return "The device is not paired with this Mac."
        case .notSupported: return "This device cannot take that kind of message."
        }
    }
}
