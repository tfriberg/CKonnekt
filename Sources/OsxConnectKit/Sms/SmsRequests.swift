import Foundation

/// The packets the Mac sends to the phone about texts.
///
/// The names and fields are the ones the phone reads, so they cannot change.
public enum SmsRequests {
    /// Asks the phone for its conversations, newest first.
    public static func conversations() -> NetworkPacket {
        NetworkPacket(type: .smsRequestConversations)
    }

    /// Asks the phone for the messages in one conversation.
    public static func conversation(threadId: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .smsRequestConversation)
        packet["threadId"] = threadIdValue(threadId)
        return packet
    }

    /// Asks the phone for the messages that came after `from`.
    ///
    /// Not every phone honours `from`, so the answer is merged, never
    /// replaced.
    public static func messages(since date: Date) -> NetworkPacket {
        var packet = NetworkPacket(type: .smsRequest)
        packet["from"] = .number(date.timeIntervalSince1970 * 1000)
        return packet
    }

    /// One text message to one number.
    ///
    /// `event` is 1 for a message that is being sent, and the thread id ties
    /// it to the conversation the user is reading.
    public static func send(threadId: String, address: String, body: String) -> NetworkPacket {
        let message: [String: JSONValue] = [
            "body": .string(body),
            "event": .number(1),
            "threadId": threadIdValue(threadId),
            "address": .string(address),
            "addresses": .array([.object(["address": .string(address)])]),
        ]
        var packet = NetworkPacket(type: .smsMessages)
        packet["version"] = .number(2)
        packet["messages"] = .array([.object(message)])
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
