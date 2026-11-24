import Foundation

/// A quiet period for phone notifications.
///
/// A suppressed notification is still kept in CKonnekt. It is only kept out
/// of Notification Center.
public struct NotificationSuppression: Codable, Sendable, Equatable {
    /// How long phone notifications stay quiet.
    public enum Duration: String, Codable, CaseIterable, Sendable {
        case thirtyMinutes
        case oneHour
        case twoHours
        case indefinite

        /// The length of the quiet period, or nil when it has no end.
        public var seconds: TimeInterval? {
            switch self {
            case .thirtyMinutes: 30 * 60
            case .oneHour: 60 * 60
            case .twoHours: 2 * 60 * 60
            case .indefinite: nil
            }
        }
    }

    /// The chosen length.
    public let duration: Duration
    /// When the quiet period began.
    public let startedAt: Date
    /// When the quiet period ends, or nil when it lasts until turned off.
    public let endsAt: Date?

    public init(duration: Duration, startedAt: Date = Date()) {
        self.duration = duration
        self.startedAt = startedAt
        self.endsAt = duration.seconds.map { startedAt.addingTimeInterval($0) }
    }

    /// True while the quiet period is running.
    public func isActive(at now: Date = Date()) -> Bool {
        guard now >= startedAt else { return false }
        guard let endsAt else { return true }
        return now < endsAt
    }
}
