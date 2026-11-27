import Foundation

/// A KDE Connect packet: one line of JSON, terminated by a newline.
///
/// The wire format is fixed by the KDE Connect protocol. Every packet has an
/// envelope of `id`, `type` and `body`. Binary payloads add `payloadSize` and
/// `payloadTransferInfo` next to them.
///
/// See docs/research/protocol.md.
public struct NetworkPacket: Sendable, Equatable {
    /// The protocol version this app speaks. The phone rejects a lower one.
    public static let protocolVersion = 8

    /// The packet type names this app uses.
    public enum PacketType: String, Sendable {
        case identity = "kdeconnect.identity"
        case pair = "kdeconnect.pair"

        case battery = "kdeconnect.battery"
        case clipboard = "kdeconnect.clipboard"
        case clipboardConnect = "kdeconnect.clipboard.connect"
        case clipboardFile = "kdeconnect.clipboard.file"

        // The phone uses the mousepad packet for its remote pointer and
        // keyboard. The presenter plugin uses the same keyboard packet for
        // the buttons beside the presentation pointer.
        case presenter = "kdeconnect.presenter"
        case mousepadRequest = "kdeconnect.mousepad.request"
        case mousepadKeyboardState = "kdeconnect.mousepad.keyboardstate"

        // The phone asks the Mac to control its current media player.
        case mpris = "kdeconnect.mpris"
        case mprisRequest = "kdeconnect.mpris.request"

        case notification = "kdeconnect.notification"
        case notificationRequest = "kdeconnect.notification.request"
        case notificationReply = "kdeconnect.notification.reply"
        case notificationAction = "kdeconnect.notification.action"

        case smsMessages = "kdeconnect.sms.messages"
        case smsRequest = "kdeconnect.sms.request"
        case smsRequestConversations = "kdeconnect.sms.request_conversations"
        case smsRequestConversation = "kdeconnect.sms.request_conversation"
        case smsRequestAttachment = "kdeconnect.sms.request_attachment"
        case smsAttachmentFile = "kdeconnect.sms.attachment_file"

        case shareRequest = "kdeconnect.share.request"
        case shareRequestUpdate = "kdeconnect.share.request.update"

        case telephony = "kdeconnect.telephony"
        case telephonyRequestMute = "kdeconnect.telephony.request_mute"

        case contactsRequestAllUIDsTimestamps = "kdeconnect.contacts.request_all_uids_timestamps"
        // The phone spells this one in the singular, though the constant it
        // comes from is in the plural.
        case contactsRequestVCardsByUID = "kdeconnect.contacts.request_vcards_by_uid"
        case contactsResponseUIDsTimestamps = "kdeconnect.contacts.response_uids_timestamps"
        case contactsResponseVCards = "kdeconnect.contacts.response_vcards"

        case sftp = "kdeconnect.sftp"
        case sftpRequest = "kdeconnect.sftp.request"
        case ping = "kdeconnect.ping"
        case findMyPhone = "kdeconnect.findmyphone.request"
        case runCommand = "kdeconnect.runcommand"
    }

    /// The packet types this app can receive from a phone.
    public static let incomingCapabilities: Set<String> = [
        PacketType.identity.rawValue,
        PacketType.pair.rawValue,
        PacketType.battery.rawValue,
        PacketType.clipboard.rawValue,
        PacketType.clipboardConnect.rawValue,
        PacketType.clipboardFile.rawValue,
        PacketType.presenter.rawValue,
        PacketType.mousepadRequest.rawValue,
        PacketType.mprisRequest.rawValue,
        PacketType.notification.rawValue,
        PacketType.smsMessages.rawValue,
        PacketType.smsAttachmentFile.rawValue,
        PacketType.telephony.rawValue,
        PacketType.shareRequest.rawValue,
        PacketType.shareRequestUpdate.rawValue,
        PacketType.contactsResponseUIDsTimestamps.rawValue,
        PacketType.contactsResponseVCards.rawValue,
        PacketType.sftp.rawValue,
    ]

    /// The packet types this app can send to a phone.
    public static let outgoingCapabilities: Set<String> = [
        PacketType.identity.rawValue,
        PacketType.pair.rawValue,
        PacketType.battery.rawValue,
        PacketType.clipboard.rawValue,
        PacketType.clipboardConnect.rawValue,
        PacketType.clipboardFile.rawValue,
        PacketType.mousepadKeyboardState.rawValue,
        PacketType.mpris.rawValue,
        PacketType.notificationRequest.rawValue,
        PacketType.notificationReply.rawValue,
        PacketType.notificationAction.rawValue,
        PacketType.smsMessages.rawValue,
        PacketType.smsRequest.rawValue,
        PacketType.smsRequestConversations.rawValue,
        PacketType.smsRequestConversation.rawValue,
        PacketType.smsRequestAttachment.rawValue,
        PacketType.smsAttachmentFile.rawValue,
        PacketType.shareRequest.rawValue,
        PacketType.telephonyRequestMute.rawValue,
        PacketType.contactsRequestAllUIDsTimestamps.rawValue,
        PacketType.contactsRequestVCardsByUID.rawValue,
        PacketType.sftp.rawValue,
        PacketType.sftpRequest.rawValue,
        PacketType.ping.rawValue,
        PacketType.findMyPhone.rawValue,
        PacketType.runCommand.rawValue,
    ]

    /// Milliseconds since the epoch, set when the packet is built.
    public let id: Int
    /// The packet type.
    public let type: String
    /// The body fields.
    public var body: [String: JSONValue]
    /// The size of a binary payload, or nil when there is none.
    public let payloadSize: Int?
    /// How the peer reaches the payload.
    public let payloadTransferInfo: [String: JSONValue]?

    /// True when the packet belongs to the link itself rather than to a
    /// plugin.
    ///
    /// The identity and the pairing packets are how two devices find each
    /// other and trust each other, so they go out even when the other side
    /// has not said which packets it takes. Every other packet is refused
    /// when the other side did not list it.
    public var isProtocolPacket: Bool {
        type == PacketType.identity.rawValue || type == PacketType.pair.rawValue
    }

    public init(
        id: Int = Int(Date.now.timeIntervalSince1970 * 1000),
        type: String,
        body: [String: JSONValue] = [:],
        payloadSize: Int? = nil,
        payloadTransferInfo: [String: JSONValue]? = nil
    ) {
        self.id = id
        self.type = type
        self.body = body
        self.payloadSize = payloadSize
        self.payloadTransferInfo = payloadTransferInfo
    }

    public init(
        type: PacketType,
        body: [String: JSONValue] = [:],
        payloadSize: Int? = nil,
        payloadTransferInfo: [String: JSONValue]? = nil
    ) {
        self.init(
            type: type.rawValue,
            body: body,
            payloadSize: payloadSize,
            payloadTransferInfo: payloadTransferInfo
        )
    }

    /// One body field, or nil when it is absent.
    public subscript(key: String) -> JSONValue? {
        get { body[key] }
        set { body[key] = newValue }
    }

    /// One body field as a string.
    public func string(_ key: String) -> String? {
        guard case .string(let value) = body[key] else { return nil }
        return value
    }

    /// One body field as an integer.
    public func int(_ key: String) -> Int? {
        guard case .number(let value) = body[key] else { return nil }
        return Int(value)
    }

    /// One body field as a floating-point number.
    ///
    /// Pointer movement is sent as a fraction, so it must not be rounded
    /// while the packet is being read.
    public func double(_ key: String) -> Double? {
        switch body[key] {
        case .number(let value): value
        case .string(let value): Double(value)
        default: nil
        }
    }

    /// One body field as a boolean.
    ///
    /// The phone writes some flags as a word, such as `"isCancel": "true"`,
    /// so both ways of saying yes are read.
    public func bool(_ key: String) -> Bool? {
        body[key]?.boolValue
    }

    /// One body field as a list of strings.
    public func strings(_ key: String) -> [String]? {
        guard case .array(let values) = body[key] else { return nil }
        return values.compactMap { value in
            guard case .string(let text) = value else { return nil }
            return text
        }
    }
}

/// The JSON values that can appear in a packet body.
public enum JSONValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    /// The value as text, for the fields the protocol sends as strings.
    public var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    /// The value as a number.
    public var numberValue: Double? {
        guard case .number(let value) = self else { return nil }
        return value
    }

    /// The value as a list.
    public var arrayValue: [JSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    /// The value as an object.
    public var objectValue: [String: JSONValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    /// The value as a boolean.
    ///
    /// The phone writes some flags as a word, such as `"true"`, so both ways
    /// of saying yes are read.
    public var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .string(let text):
            if text.lowercased() == "true" { return true }
            if text.lowercased() == "false" { return false }
            return nil
        case .number(let value): return value != 0
        default: return nil
        }
    }
}

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

extension NetworkPacket: Codable {
    /// Decodes a packet from one line of the wire format.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        type = try container.decode(String.self, forKey: .type)
        body = try container.decodeIfPresent([String: JSONValue].self, forKey: .body) ?? [:]
        payloadSize = try container.decodeIfPresent(Int.self, forKey: .payloadSize)
        payloadTransferInfo = try container.decodeIfPresent([String: JSONValue].self, forKey: .payloadTransferInfo)
    }

    /// Encodes a packet to one line of the wire format.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(payloadSize, forKey: .payloadSize)
        try container.encodeIfPresent(payloadTransferInfo, forKey: .payloadTransferInfo)
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, body, payloadSize, payloadTransferInfo
    }
}

extension NetworkPacket {
    /// The packet as JSON, with no line terminator.
    ///
    /// The TCP framing puts a newline after every packet. The UDP identity
    /// packet has no framing, so it goes out as plain JSON.
    public var json: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else {
            return Data(#"{"id":0,"type":"kdeconnect.error","body":{}}"#.utf8)
        }
        return data
    }

    /// The packet as one line of JSON, with the trailing newline.
    public var serialized: Data {
        json + Data([0x0A])
    }

    /// Reads a packet from one line of the wire format.
    public static func parse(_ data: Data) -> NetworkPacket? {
        let decoder = JSONDecoder()
        guard let packet = try? decoder.decode(NetworkPacket.self, from: data),
              !packet.type.isEmpty
        else { return nil }
        return packet
    }
}
