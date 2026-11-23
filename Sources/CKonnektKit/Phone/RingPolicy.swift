import Foundation

/// How often the phone may be made to ring.
///
/// A ring is loud and the phone keeps ringing for a while, so a second tap
/// right after the first is a mistake, not a request. The policy is a value,
/// so it can be tested without a phone.
public struct RingPolicy: Sendable, Equatable {
    /// How long after a ring the next one is ignored.
    public static let minimumInterval: TimeInterval = 5

    /// When the phone was last asked to ring.
    public private(set) var lastRing: Date?

    public init(lastRing: Date? = nil) {
        self.lastRing = lastRing
    }

    /// True when a ring now would reach the phone.
    public func canRing(at now: Date = .now) -> Bool {
        guard let lastRing else { return true }
        return now.timeIntervalSince(lastRing) >= Self.minimumInterval
    }

    /// The policy after a ring went out.
    public func ringing(at now: Date = .now) -> RingPolicy {
        RingPolicy(lastRing: now)
    }
}
