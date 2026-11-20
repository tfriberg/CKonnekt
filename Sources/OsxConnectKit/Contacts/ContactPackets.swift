import Foundation

/// A contact the phone knows.
///
/// The phone sends the contacts as vCards, the same text every other app
/// uses. Only the parts the Mac needs are read here: the name and the
/// numbers.
public struct PhoneContact: Sendable, Equatable {
    /// The phone's id for the contact.
    public let uid: String
    /// The name to show.
    public let name: String
    /// The numbers the contact has.
    public let numbers: [String]

    public init(uid: String, name: String = "", numbers: [String] = []) {
        self.uid = uid
        self.name = name
        self.numbers = numbers
    }

    /// The first number, which is the one a call would use.
    public var number: String? {
        numbers.first
    }
}

/// The packets for the contacts on the phone.
public enum ContactPackets {
    /// Asks for every contact and when it last changed.
    public static func allUIDsAndTimestamps() -> NetworkPacket {
        NetworkPacket(type: .contactsRequestAllUIDsTimestamps)
    }

    /// Asks for the vCards of some contacts.
    public static func vCards(uids: [String]) -> NetworkPacket {
        var packet = NetworkPacket(type: .contactsRequestVCardsByUIDs)
        packet["uids"] = .array(uids.map { .string($0) })
        return packet
    }

    /// Reads the list of contacts and their timestamps.
    ///
    /// The phone sends `uids`, an array of `uid` and `timestamp` pairs.
    public static func parseUIDs(_ packet: NetworkPacket) -> [String] {
        guard let list = packet["uids"]?.arrayValue else { return [] }
        return list.compactMap { value in
            guard let fields = value.objectValue else { return nil }
            guard let uid = fields["uid"]?.stringValue, uid.isEmpty == false else { return nil }
            return uid
        }
    }

    /// Reads the vCards the phone sent.
    ///
    /// Newer phones send the card as one string, older ones send it as a
    /// list of lines. Both are the same card.
    public static func parseVCards(_ packet: NetworkPacket) -> [PhoneContact] {
        guard let list = packet["vCards"]?.arrayValue else { return [] }
        return list.compactMap { value in
            guard let fields = value.objectValue,
                  let uid = fields["uid"]?.stringValue,
                  let card = vCardText(fields["vCard"])
            else { return nil }
            return PhoneContact(uid: uid, name: name(in: card), numbers: numbers(in: card))
        }
    }

    /// The vCard as text, whether the phone sent it as one string or as a
    /// list of lines.
    private static func vCardText(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let text): return text
        case .array(let lines):
            let text = lines.compactMap(\.stringValue).joined(separator: "\n")
            return text.isEmpty ? nil : text
        default: return nil
        }
    }

    /// The name in a vCard.
    ///
    /// `FN` is the full name the phone shows. `N` is the name in parts, and
    /// is the fallback.
    private static func name(in card: String) -> String {
        if let full = firstValue("FN", in: card) { return full }
        guard let parts = firstValue("N", in: card) else { return "" }
        let names = parts.split(separator: ";").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let given = names.count > 1 ? names[1] : ""
        let family = names.count > 0 ? names[0] : ""
        return [given, family].filter { $0.isEmpty == false }.joined(separator: " ")
    }

    /// The numbers in a vCard.
    private static func numbers(in card: String) -> [String] {
        card.split(whereSeparator: \.isNewline).compactMap { line in
            let upper = line.uppercased()
            guard upper.hasPrefix("TEL") else { return nil }
            // The value is after the colon. A type after a semicolon, such
            // as "CELL", is dropped.
            guard let colon = line.firstIndex(of: ":") else { return nil }
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if let semicolon = value.firstIndex(of: ";") { value = String(value[..<semicolon]) }
            return value.isEmpty ? nil : value
        }
    }

    /// The value of a field in a vCard, without the field name.
    private static func firstValue(_ field: String, in card: String) -> String? {
        for line in card.split(whereSeparator: \.isNewline) {
            let upper = line.uppercased()
            guard upper.hasPrefix(field) else { continue }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty == false { return value }
        }
        return nil
    }
}
