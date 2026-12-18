import Foundation

/// The packets the Mac sends to the phone about texts.
///
/// The names and fields are the ones the phone reads, so they cannot change.
/// The phone answers every request with `kdeconnect.sms.messages`, one
/// message at a time.
public enum SmsRequests {
    /// Asks the phone for the newest message in every conversation.
    ///
    /// The request has no body. The phone answers with one
    /// `kdeconnect.sms.messages` packet per conversation, each holding the
    /// newest message of that conversation.
    public static func conversations() -> NetworkPacket {
        NetworkPacket(type: .smsRequestConversations)
    }

    /// Asks the phone for the messages in one conversation.
    ///
    /// The phone reads the thread id from `threadID`, with the capital D.
    /// It answers with the messages in `kdeconnect.sms.messages`.
    public static func conversation(threadId: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .smsRequestConversation)
        packet["threadID"] = threadIdValue(threadId)
        packet["numberToRequest"] = .number(100)
        return packet
    }

    /// One text message to one number.
    ///
    /// The phone reads the text from `messageBody` and the number from
    /// `addresses`. `subID` picks the SIM on a phone with two.
    public static func send(
        address: String,
        body: String,
        subscriptionId: String = ""
    ) -> NetworkPacket {
        var packet = NetworkPacket(type: .smsRequest)
        packet["version"] = .number(2)
        packet["messageBody"] = .string(body)
        packet["addresses"] = .array([.object(["address": .string(address)])])
        // Older phones read the number from here instead of the list.
        packet["phoneNumber"] = .string(address)
        if subscriptionId.isEmpty == false, let number = Int(subscriptionId) {
            packet["subID"] = .number(Double(number))
        }
        return packet
    }

    /// Asks the phone for the full file attached to a message.
    ///
    /// The phone sends a small preview with the message. The full file stays
    /// in the phone's message database and is named by its part id.
    public static func attachment(partId: Int64, uniqueIdentifier: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .smsRequestAttachment)
        packet["part_id"] = .number(Double(partId))
        packet["unique_identifier"] = .string(uniqueIdentifier)
        return packet
    }

    /// The thread id the way the phone expects it.
    ///
    /// Android groups threads by a number, and a number sent as a string is
    /// not the same key. A thread id the phone made up as text is passed
    /// through unchanged.
    static func threadIdValue(_ threadId: String) -> JSONValue {
        if let number = Int(threadId) { return .number(Double(number)) }
        return .string(threadId)
    }
}

/// Whether a typed message can be sent.
public enum SmsCompose {
    /// True when there is something to send.
    ///
    /// A message of spaces is the same as no message: the phone would show an
    /// empty bubble.
    public static func canSend(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    /// The text that goes over the wire, with the surrounding space gone.
    public static func body(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
