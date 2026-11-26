import Foundation

/// The ring cooldown for every paired phone.
///
/// The cooldown belongs to one phone. Ringing one phone must not stop the
/// user from ringing another phone in the same few seconds.
public struct RingPolicyBook: Sendable, Equatable {
    private var policies: [String: RingPolicy] = [:]

    public init() {}

    /// True when this phone may be rung now.
    public func canRing(deviceId: String, at now: Date = .now) -> Bool {
        let policy = policies[deviceId] ?? RingPolicy()
        return policy.canRing(at: now)
    }

    /// Starts the cooldown for one phone.
    public mutating func recordRing(deviceId: String, at now: Date = .now) {
        let policy = policies[deviceId] ?? RingPolicy()
        policies[deviceId] = policy.ringing(at: now)
    }
}
