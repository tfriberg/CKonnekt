import Foundation

/// An alert that came from the phone.
///
/// The phone sends the alerts it shows in its shade. A phone app that
/// updates its alert sends the same id again, and a dismissed alert comes
/// back with `isCancel` set.
public struct PhoneAlert: Sendable, Equatable {
    /// The phone's id for the alert.
    ///
    /// The id is what the phone uses to tell the alert apart from the
    /// others, and what it wants back when an action is picked.
    public let id: String
    /// The app the alert came from.
    public let appName: String
    /// The title of the alert.
    public let title: String
    /// The body of the alert.
    public let text: String
    /// When the alert arrived on the phone.
    public let timestamp: Date?
    /// The actions the phone offers, in order.
    public let actionTitles: [String]
    /// The id the phone uses for an inline reply, when it offers one.
    public let replyId: String?
    /// Whether the alert can be dismissed on the phone.
    public let isClearable: Bool
    /// Whether the alert arrived without a sound.
    public let isSilent: Bool
    /// True when the alert was dismissed on the phone.
    public let isCancelled: Bool
    /// The conversation the alert belongs to, when it is a message.
    ///
    /// The phone sends the last few messages of a conversation, newest
    /// last. It is empty for an alert that is not a message.
    public let conversation: [ConversationMessage]
    /// The name of the group the conversation belongs to.
    ///
    /// The phone sends it for a group chat and leaves it out for a chat with
    /// one person.
    public let groupName: String
    /// The hash of the app icon that came with the alert.
    ///
    /// The phone may send only the hash when it assumes the Mac already has
    /// that icon from an earlier alert.
    public let payloadHash: String?

    public init(
        id: String,
        appName: String,
        title: String,
        text: String,
        timestamp: Date?,
        actionTitles: [String],
        replyId: String?,
        isClearable: Bool,
        isSilent: Bool,
        isCancelled: Bool,
        conversation: [ConversationMessage] = [],
        groupName: String = "",
        payloadHash: String? = nil
    ) {
        self.id = id
        self.appName = appName
        self.title = title
        self.text = text
        self.timestamp = timestamp
        self.actionTitles = actionTitles
        self.replyId = replyId
        self.isClearable = isClearable
        self.isSilent = isSilent
        self.isCancelled = isCancelled
        self.conversation = conversation
        self.groupName = groupName
        self.payloadHash = payloadHash
    }

    /// Reads an alert out of a packet from the phone.
    ///
    /// Returns nil when the packet is not an alert, or when it carries no
    /// id to tell the alerts apart by.
    public static func parse(_ packet: NetworkPacket) -> PhoneAlert? {
        guard packet.type == NetworkPacket.PacketType.notification.rawValue else { return nil }
        guard let id = packet.string("id"), id.isEmpty == false else { return nil }

        return PhoneAlert(
            id: id,
            appName: packet.string("appName") ?? "",
            title: packet.string("title") ?? "",
            text: packet.string("text") ?? "",
            timestamp: timestamp(in: packet),
            actionTitles: packet.strings("actions") ?? [],
            replyId: packet.string("requestReplyId"),
            isClearable: packet.bool("isClearable") ?? false,
            isSilent: packet.bool("silent") ?? false,
            isCancelled: packet.bool("isCancel") ?? false,
            conversation: conversation(in: packet),
            groupName: packet.string("groupName") ?? "",
            payloadHash: packet.string("payloadHash")
        )
    }

    /// Reads the conversation out of the packet.
    ///
    /// The phone sends the messages as objects, each with a `sender` and a
    /// `content`. A client that sends plain strings instead is read as well:
    /// the whole string is the message and the sender is left out.
    private static func conversation(in packet: NetworkPacket) -> [ConversationMessage] {
        guard case .array(let values)? = packet["conversation"] else { return [] }
        return values.compactMap { value in
            switch value {
            case .object(let fields):
                return ConversationMessage(
                    sender: fields["sender"]?.stringValue ?? "",
                    content: fields["content"]?.stringValue ?? ""
                )
            case .string(let text):
                return ConversationMessage(sender: "", content: text)
            default:
                return nil
            }
        }
    }

    /// True when the alert carries a conversation.
    public var isConversation: Bool {
        conversation.isEmpty == false
    }

    /// True when the conversation is a group.
    public var isGroupConversation: Bool {
        groupName.isEmpty == false
    }

    /// The name the alert is shown under.
    ///
    /// A group chat is named after the group, whatever the phone called the
    /// title. A chat with one person is named after the title, which is the
    /// name of the person.
    public var displayTitle: String {
        groupName.isEmpty ? title : groupName
    }

    /// Reads the time of the alert.
    ///
    /// The phone sends the time as a string of milliseconds since the
    /// epoch. Some clients send it as a number, so both are read.
    private static func timestamp(in packet: NetworkPacket) -> Date? {
        let milliseconds: Double?
        if let text = packet.string("time") {
            milliseconds = Double(text)
        } else {
            milliseconds = packet.int("time").map(Double.init)
        }
        guard let milliseconds else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }
}
