import Foundation

/// The locate cooldown for every paired phone.
///
/// The cooldown belongs to one phone. Locating one phone must not stop the
/// user from locating another phone in the same few seconds.
public struct LocatePolicyBook: Sendable, Equatable {
    private var policies: [String: LocatePolicy] = [:]

    public init() {}

    /// True when this phone may be located now.
    public func canLocate(deviceId: String, at now: Date = .now) -> Bool {
        let policy = policies[deviceId] ?? LocatePolicy()
        return policy.canLocate(at: now)
    }

    /// Starts the cooldown for one phone.
    public mutating func recordLocate(deviceId: String, at now: Date = .now) {
        let policy = policies[deviceId] ?? LocatePolicy()
        policies[deviceId] = policy.locating(at: now)
    }
}
