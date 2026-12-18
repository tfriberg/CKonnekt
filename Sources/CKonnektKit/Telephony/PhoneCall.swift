import Foundation

/// A call the phone is reporting.
///
/// The protocol can tell the Mac that a call is ringing or was missed. It has
/// no way to answer or decline, so the Mac only ever shows an alert.
///
/// TODO: Identify the originating app, including Signal, only when the stock
/// protocol provides a stable originating-app id or call id. The current
/// telephony packet has neither, so a timed notification match is not proof.
public struct PhoneCall: Sendable, Equatable {
    /// What the phone says is happening.
    public enum Event: String, Sendable {
        case ringing
        case talking
        case missedCall
    }

    /// What the phone says is happening, or nil for an event this app does
    /// not know.
    public let event: Event?
    /// The number the call is with.
    public let phoneNumber: String
    /// The name the phone shows for the number, when it has one.
    public let contactName: String
    /// True when the phone says the call is over or was answered elsewhere.
    public let isCancelled: Bool

    public init(event: Event?, phoneNumber: String = "", contactName: String = "", isCancelled: Bool = false) {
        self.event = event
        self.phoneNumber = phoneNumber
        self.contactName = contactName
        self.isCancelled = isCancelled
    }

    /// The notification id for this call, so the end of the call can take
    /// the alert away.
    public var identifier: String {
        "call-\(phoneNumber)"
    }

    /// What to show, or nil when the packet raises no alert.
    ///
    /// `talking` means the call was answered, and the phone is the one
    /// handling it. A cancellation is not an alert either: it takes the
    /// ringing alert away.
    public var notice: CallNotice? {
        guard isCancelled == false else { return nil }
        switch event {
        case .ringing:
            return CallNotice(
                title: name,
                body: "Incoming call from \(name)",
                isMissed: false
            )
        case .missedCall:
            return CallNotice(
                title: name,
                body: "Missed call from \(name)",
                isMissed: true
            )
        case .talking, nil:
            return nil
        }
    }

    /// The name to show: the contact name, or the number.
    public var name: String {
        contactName.isEmpty ? phoneNumber : contactName
    }

    /// Reads a `kdeconnect.telephony` packet.
    public static func parse(_ packet: NetworkPacket) -> PhoneCall? {
        guard packet.type == NetworkPacket.PacketType.telephony.rawValue else { return nil }
        let event = packet.string("event").flatMap(Event.init(rawValue:))
        let number = packet.string("phoneNumber") ?? ""
        let name = packet.string("contactName") ?? ""
        guard event != nil || packet.bool("isCancel") == true || number.isEmpty == false else { return nil }
        return PhoneCall(
            event: event,
            phoneNumber: number,
            contactName: name,
            isCancelled: packet.bool("isCancel") == true
        )
    }
}

/// The alert for one call.
public struct CallNotice: Sendable, Equatable {
    /// The name, or the number.
    public let title: String
    /// The line under it.
    public let body: String
    /// True for a call that was not answered.
    public let isMissed: Bool

    public init(title: String, body: String, isMissed: Bool) {
        self.title = title
        self.body = body
        self.isMissed = isMissed
    }
}
