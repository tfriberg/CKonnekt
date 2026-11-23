import Foundation

/// The packets the Mac sends to the phone about its alerts.
///
/// The names are the ones the protocol uses. The phone reads them, so they
/// cannot be changed.
public enum NotificationRequests {
    /// Asks the phone for the alerts it is showing right now.
    ///
    /// The phone keeps its alerts, and sends them all when it is asked.
    public static func currentAlerts() -> NetworkPacket {
        var packet = NetworkPacket(type: .notificationRequest)
        packet["request"] = .bool(true)
        return packet
    }

    /// A reply to an alert.
    ///
    /// The reply id is the one the phone put in the alert. The phone needs
    /// it to find the notification the reply belongs to.
    public static func reply(replyId: String, message: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .notificationReply)
        packet["requestReplyId"] = .string(replyId)
        packet["message"] = .string(message)
        return packet
    }

    /// One of the actions the phone offered on an alert.
    ///
    /// The phone looks the action up by its title, so the title is what
    /// goes over the wire.
    public static func action(notificationId: String, title: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .notificationAction)
        packet["key"] = .string(notificationId)
        packet["action"] = .string(title)
        return packet
    }

    /// Takes an alert away on the phone.
    ///
    /// The phone reads the id from the `cancel` field. The `isCancel` field
    /// is the other way round: the phone sets it when the user dismisses an
    /// alert there.
    public static func clear(notificationId: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .notificationRequest)
        packet["cancel"] = .string(notificationId)
        return packet
    }
}
