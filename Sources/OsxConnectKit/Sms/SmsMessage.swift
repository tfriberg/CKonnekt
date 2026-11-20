import Foundation

/// One text message, either on the phone or sent from the Mac.
public struct SmsMessage: Sendable, Equatable {
    /// The phone's id for the message. A message the Mac sent before the
    /// phone echoed it has an id of the app's own.
    public let id: String
    /// The thread the message belongs to.
    public let threadId: String
    /// The number on the other side.
    public let address: String
    /// The text.
    public let body: String
    /// When it was sent.
    public let date: Date?
    /// True when it went out from the phone or the Mac.
    public let isOutgoing: Bool
    /// True when the phone says it has been read.
    public let isRead: Bool
    /// The SIM the message came in on, for phones with two.
    public let subscriptionId: String

    public init(
        id: String,
        threadId: String = "",
        address: String = "",
        body: String = "",
        date: Date? = nil,
        isOutgoing: Bool = false,
        isRead: Bool = true,
        subscriptionId: String = ""
    ) {
        self.id = id
        self.threadId = threadId
        self.address = address
        self.body = body
        self.date = date
        self.isOutgoing = isOutgoing
        self.isRead = isRead
        self.subscriptionId = subscriptionId
    }

    /// Reads the messages out of a packet.
    ///
    /// The phone answers every request with `kdeconnect.sms.messages`: the
    /// newest message of every conversation, the messages of the thread the
    /// user opened, and the echo of a message the Mac sent.
    ///
    /// The phone names the thread `thread_id`, with the underscore. The
    /// packet may carry the thread id at the top as well, for a phone that
    /// leaves it off the messages.
    public static func parse(_ packet: NetworkPacket) -> [SmsMessage] {
        guard let list = packet["messages"]?.arrayValue else { return [] }
        let packetThreadId = field(packet["thread_id"]) ?? field(packet["threadId"]) ?? ""
        return list.compactMap { value in
            guard let fields = value.objectValue else { return nil }
            let id = field(fields["_id"]) ?? field(fields["id"]) ?? ""
            let threadId = field(fields["thread_id"]) ?? field(fields["threadId"]) ?? packetThreadId
            guard id.isEmpty == false || fields["body"] != nil else { return nil }

            return SmsMessage(
                id: id.isEmpty ? UUID().uuidString : id,
                threadId: threadId,
                address: address(fields),
                body: field(fields["body"]) ?? "",
                date: date(fields),
                isOutgoing: isOutgoing(fields),
                isRead: isRead(fields),
                subscriptionId: field(fields["sub_id"]) ?? field(fields["subscriptionId"]) ?? ""
            )
        }
    }

    /// The number the message is with.
    ///
    /// Newer phones send `addresses` as objects, older ones send an `address`
    /// string. Both mean the same thing.
    private static func address(_ fields: [String: JSONValue]) -> String {
        if let direct = field(fields["address"]), direct.isEmpty == false { return direct }
        guard let list = fields["addresses"]?.arrayValue else { return "" }
        for value in list {
            if let text = field(value), text.isEmpty == false { return text }
            if let object = value.objectValue, let text = field(object["address"]), text.isEmpty == false {
                return text
            }
        }
        return ""
    }

    /// Whether the message went out.
    ///
    /// The phone says which way a message went with `type`, the Android SMS
    /// message type: 1 is the inbox, 2 sent, 3 a draft, 4 on its way out,
    /// 5 failed and 6 queued.
    ///
    /// `event` is a set of flags about the message itself, such as "this one
    /// has a text", so it only says which way it went when the phone leaves
    /// out `type`. Older senders used 0 for received and 1 for sent.
    private static func isOutgoing(_ fields: [String: JSONValue]) -> Bool {
        if let type = field(fields["type"]).flatMap(Int.init) {
            switch type {
            case 2, 3, 4, 5, 6: return true
            default: return false
            }
        }
        if let event = field(fields["event"]).flatMap(Int.init) { return event == 1 }
        return false
    }

    /// Whether the phone says the message has been read.
    private static func isRead(_ fields: [String: JSONValue]) -> Bool {
        guard let read = fields["read"] else { return true }
        switch read {
        case .bool(let value): return value
        case .number(let value): return value != 0
        case .string(let value): return value != "0"
        default: return true
        }
    }

    /// When the message was sent, from milliseconds or seconds.
    private static func date(_ fields: [String: JSONValue]) -> Date? {
        guard let raw = field(fields["date"]).flatMap(TimeInterval.init) else { return nil }
        return Date(timeIntervalSince1970: raw > 100_000_000_000 ? raw / 1000 : raw)
    }

    /// A field as text, whether the phone sent it as a string or a number.
    private static func field(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let text): return text
        case .number(let number): return number == number.rounded() ? String(Int(number)) : String(number)
        case .bool(let flag): return flag ? "1" : "0"
        default: return nil
        }
    }
}

/// What the list of conversations shows for the newest message.
public enum SmsPreview {
    /// The first lines of a message, for a row that must stay one line tall.
    ///
    /// The thread itself shows the whole message, so this only shortens the
    /// list preview.
    public static func preview(_ body: String, lines: Int = 3) -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return "" }
        let all = trimmed.split(separator: "\n", omittingEmptySubsequences: false)
        guard all.count > lines else { return trimmed }
        return all.prefix(lines).joined(separator: "\n") + "…"
    }
}
