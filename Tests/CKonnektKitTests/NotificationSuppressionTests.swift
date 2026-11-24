import Foundation
import Testing

@testable import CKonnektKit

@Suite("Notification suppression")
struct NotificationSuppressionTests {
    private let startedAt = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("The quiet period has the requested length")
    func durations() {
        #expect(NotificationSuppression.Duration.thirtyMinutes.seconds == 30 * 60.0)
        #expect(NotificationSuppression.Duration.oneHour.seconds == 60 * 60.0)
        #expect(NotificationSuppression.Duration.twoHours.seconds == 2 * 60 * 60.0)
        #expect(NotificationSuppression.Duration.indefinite.seconds == nil)
    }

    @Test("A timed quiet period ends at the right time")
    func timedPeriod() {
        let suppression = NotificationSuppression(duration: .oneHour, startedAt: startedAt)

        #expect(suppression.endsAt == startedAt.addingTimeInterval(60 * 60))
        #expect(suppression.isActive(at: startedAt))
        #expect(suppression.isActive(at: startedAt.addingTimeInterval(60 * 60 - 1)))
        #expect(suppression.isActive(at: startedAt.addingTimeInterval(60 * 60)) == false)
        #expect(suppression.isActive(at: startedAt.addingTimeInterval(-1)) == false)
    }

    @Test("A quiet period can stay on until it is turned off")
    func indefinitePeriod() {
        let suppression = NotificationSuppression(duration: .indefinite, startedAt: startedAt)

        #expect(suppression.endsAt == nil)
        #expect(suppression.isActive(at: startedAt.addingTimeInterval(365 * 24 * 60 * 60)))
    }

    @Test("A quiet period can be saved and read back")
    func codableRoundTrip() throws {
        let original = NotificationSuppression(duration: .twoHours, startedAt: startedAt)
        let data = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(NotificationSuppression.self, from: data)

        #expect(restored == original)
    }
}
