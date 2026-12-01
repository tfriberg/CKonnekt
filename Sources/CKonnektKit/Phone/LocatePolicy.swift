import Foundation

/// How often the phone may be located.
///
/// A locate makes the phone ring, and it keeps ringing for a while, so a
/// second tap right after the first is a mistake, not a request. The policy
/// is a value, so it can be tested without a phone.
public struct LocatePolicy: Sendable, Equatable {
    /// How long after a locate the next one is ignored.
    public static let minimumInterval: TimeInterval = 5

    /// When the phone was last asked to locate.
    public private(set) var lastLocate: Date?

    public init(lastLocate: Date? = nil) {
        self.lastLocate = lastLocate
    }

    /// True when a locate now would reach the phone.
    public func canLocate(at now: Date = .now) -> Bool {
        guard let lastLocate else { return true }
        return now.timeIntervalSince(lastLocate) >= Self.minimumInterval
    }

    /// The policy after a locate went out.
    public func locating(at now: Date = .now) -> LocatePolicy {
        LocatePolicy(lastLocate: now)
    }
}
