import Foundation

/// One file attached to a message.
///
/// The phone sends a small preview with the message and keeps the full file
/// in its message database. The part id asks for the full file later.
public struct SmsAttachment: Sendable, Equatable {
    /// The phone's id for the file part.
    public let partId: Int64
    /// The kind of file, such as `image/jpeg`.
    public let mimeType: String
    /// The small preview, encoded as base64.
    public let encodedThumbnail: String?
    /// The name the phone knows the file by.
    public let uniqueIdentifier: String

    public init(
        partId: Int64 = -1,
        mimeType: String = "",
        encodedThumbnail: String? = nil,
        uniqueIdentifier: String = ""
    ) {
        self.partId = partId
        self.mimeType = mimeType
        self.encodedThumbnail = encodedThumbnail
        self.uniqueIdentifier = uniqueIdentifier
    }
}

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
    /// What the phone says about the text getting out.
    ///
    /// The Android type says it: 2 sent, 4 on its way out, 5 failed, 6
    /// queued. A text that came in has no state, and a text the Mac sent has
    /// none until the phone echoes it back.
    public let deliveryState: String?
    /// True when the phone says it has been read.
    public let isRead: Bool
    /// The SIM the message came in on, for phones with two.
    public let subscriptionId: String
    /// The files attached to the message.
    public let attachments: [SmsAttachment]

    public init(
        id: String,
        threadId: String = "",
        address: String = "",
        body: String = "",
        date: Date? = nil,
        isOutgoing: Bool = false,
        deliveryState: String? = nil,
        isRead: Bool = true,
        subscriptionId: String = "",
        attachments: [SmsAttachment] = []
    ) {
        self.id = id
        self.threadId = threadId
        self.address = address
        self.body = body
        self.date = date
        self.isOutgoing = isOutgoing
        self.deliveryState = deliveryState
        self.isRead = isRead
        self.subscriptionId = subscriptionId
        self.attachments = attachments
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
                deliveryState: deliveryState(fields),
                isRead: isRead(fields),
                subscriptionId: field(fields["sub_id"]) ?? field(fields["subscriptionId"]) ?? "",
                attachments: attachments(fields)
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

    /// The files attached to a message.
    ///
    /// The phone names every part of an MMS and gives a small preview for
    /// pictures and videos. The full file is fetched separately with the
    /// part id.
    private static func attachments(_ fields: [String: JSONValue]) -> [SmsAttachment] {
        guard let list = fields["attachments"]?.arrayValue else { return [] }
        return list.compactMap { value in
            guard let fields = value.objectValue else { return nil }
            let identifier = field(fields["unique_identifier"]) ?? ""
            guard identifier.isEmpty == false else { return nil }
            let partId = field(fields["part_id"]).flatMap(Int64.init) ?? -1
            return SmsAttachment(
                partId: partId,
                mimeType: field(fields["mime_type"]) ?? "",
                encodedThumbnail: field(fields["encoded_thumbnail"]),
                uniqueIdentifier: identifier
            )
        }
    }

    /// Whether the message went out.
    ///
    /// The phone says which way a message went with `type`, the Android SMS
    /// message type: 1 is the inbox, 2 sent, 3 a draft, 4 on its way out,
    /// 5 failed and 6 queued.
    ///
    /// `event` says nothing about the direction. It is a set of flags about
    /// the message itself: 1 for "this one has a text" and 2 for "this one
    /// has more than one recipient". The phone sets 1 on every text message,
    /// whichever way it went, so a message without a type is taken to be one
    /// that came in.
    private static func isOutgoing(_ fields: [String: JSONValue]) -> Bool {
        guard let type = field(fields["type"]).flatMap(Int.init) else { return false }
        switch type {
        case 2, 3, 4, 5, 6: return true
        default: return false
        }
    }

    /// What the phone says about the text getting out.
    ///
    /// The Android type says it: 2 sent, 3 draft, 4 on its way out, 5
    /// failed, 6 queued. A text that came in has no state.
    private static func deliveryState(_ fields: [String: JSONValue]) -> String? {
        guard let type = field(fields["type"]).flatMap(Int.init) else { return nil }
        switch type {
        case 2: return SmsDelivery.sent.rawValue
        case 3: return SmsDelivery.draft.rawValue
        case 4, 6: return SmsDelivery.androidSending.rawValue
        case 5: return SmsDelivery.androidFailed.rawValue
        default: return nil
        }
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
