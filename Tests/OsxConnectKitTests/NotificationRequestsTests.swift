import Foundation
import Testing

@testable import OsxConnectKit

@Suite("Notification requests")
struct NotificationRequestsTests {
    /// The phone sends the alerts it is showing when it is asked for them.
    @Test("The phone is asked for the alerts it is showing")
    func asksForTheCurrentAlerts() {
        let packet = NotificationRequests.currentAlerts()
        #expect(packet.type == "kdeconnect.notification.request")
        #expect(packet.bool("request") == true)
    }

    /// The reply carries the id the phone put in the alert, so the phone
    /// knows which alert the reply belongs to.
    @Test("A reply carries the reply id and the message")
    func aReply() {
        let packet = NotificationRequests.reply(replyId: "reply-1", message: "On my way")
        #expect(packet.type == "kdeconnect.notification.reply")
        #expect(packet.string("requestReplyId") == "reply-1")
        #expect(packet.string("message") == "On my way")
    }

    /// The phone looks an action up by its title, so the title is what goes
    /// over the wire.
    @Test("An action carries the id of the alert and the title")
    func anAction() {
        let packet = NotificationRequests.action(notificationId: "alert-1", title: "Mark as Read")
        #expect(packet.type == "kdeconnect.notification.action")
        #expect(packet.string("key") == "alert-1")
        #expect(packet.string("action") == "Mark as Read")
    }

    /// The phone reads the id from the `cancel` field. The `isCancel` field
    /// is the other way round, and the phone would not understand it here.
    @Test("Clearing an alert uses the cancel field")
    func clearingAnAlert() {
        let packet = NotificationRequests.clear(notificationId: "alert-1")
        #expect(packet.type == "kdeconnect.notification.request")
        #expect(packet.string("cancel") == "alert-1")
        #expect(packet.bool("isCancel") == nil)
    }
}
