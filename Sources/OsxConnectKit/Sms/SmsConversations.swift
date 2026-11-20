import Foundation

/// One conversation the phone has, as it lists them.
///
/// The phone sends its threads in `kdeconnect.sms.request_conversations`,
/// newest first. The app keeps them in the store, so the list survives a
/// restart and the sidebar can show the unread count.
public struct SmsConversation: Sendable, Equatable {
    /// The phone's id for the thread.
    public let threadId: String
    /// The number the conversation is with.
    public let address: String
    /// The name the phone shows for the number, when it has one.
    public let contactName: String
    /// The newest message, as the phone previews it.
    public let snippet: String
    /// When the newest message was sent.
    public let date: Date?
    /// How many messages in the thread are unread.
    public let unreadCount: Int

    public init(
        threadId: String,
        address: String = "",
        contactName: String = "",
        snippet: String = "",
        date: Date? = nil,
        unreadCount: Int = 0
    ) {
        self.threadId = threadId
        self.address = address
        self.contactName = contactName
        self.snippet = snippet
        self.date = date
        self.unreadCount = unreadCount
    }

    /// The name to show: the contact name, or the number.
    public var title: String {
        contactName.isEmpty ? address : contactName
    }

    /// Reads the conversations out of a packet.
    ///
    /// The phone answers `kdeconnect.sms.request_conversations` with the same
    /// type and a `conversations` array. A conversation without a thread id
    /// cannot be opened, so it is left out.
    public static func parse(_ packet: NetworkPacket) -> [SmsConversation] {
        guard let list = packet["conversations"]?.arrayValue else { return [] }
        return list.compactMap { value in
            guard let fields = value.objectValue,
                  let threadId = field(fields["threadId"]), threadId.isEmpty == false
            else { return nil }

            let date = field(fields["date"]).flatMap(TimeInterval.init).map {
                // The phone sends milliseconds. A value that looks like
                // seconds already is left alone, so a phone that changes
                // its mind does not move the year 1970.
                Date(timeIntervalSince1970: $0 > 100_000_000_000 ? $0 / 1000 : $0)
            }

            return SmsConversation(
                threadId: threadId,
                address: field(fields["address"]) ?? "",
                contactName: field(fields["contactName"]) ?? "",
                snippet: field(fields["snippet"]) ?? "",
                date: date,
                unreadCount: unreadCount(fields)
            )
        }
    }

    /// How many messages are unread.
    ///
    /// Android reports the flag on the conversation as `read` (0 or 1) and
    /// sometimes sends an `unread` count as well. Either is enough.
    private static func unreadCount(_ fields: [String: JSONValue]) -> Int {
        if let count = field(fields["unread"]).flatMap(Int.init) { return max(0, count) }
        if let read = fields["read"] {
            switch read {
            case .bool(let value): return value ? 0 : 1
            case .number(let value): return value == 0 ? 1 : 0
            case .string(let value): return value == "0" ? 1 : 0
            default: break
            }
        }
        return 0
    }

    /// A field as text, whether the phone sent it as a string or a number.
    ///
    /// Android sends `threadId` as a number and `address` as a string.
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
