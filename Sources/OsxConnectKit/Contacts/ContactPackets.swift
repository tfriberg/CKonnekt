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
    /// When the contact last changed on the phone.
    ///
    /// The phone puts the same time in the `REV` line of the card as it
    /// gives in the list of contacts, so a card knows its own time.
    public let timestamp: Int

    public init(uid: String, name: String = "", numbers: [String] = [], timestamp: Int = 0) {
        self.uid = uid
        self.name = name
        self.numbers = numbers
        self.timestamp = timestamp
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
    ///
    /// The phone spells the packet type in the singular, though the constant
    /// it comes from is in the plural.
    public static func vCards(uids: [String]) -> NetworkPacket {
        var packet = NetworkPacket(type: .contactsRequestVCardsByUID)
        packet["uids"] = .array(uids.map { .string($0) })
        return packet
    }

    /// How many contacts to ask for at once.
    ///
    /// The phone answers with one packet for every batch, so the packets
    /// stay small enough for the phone to answer.
    public static let batchSize = 50

    /// The ids in batches to ask for.
    ///
    /// A phone can have thousands of contacts, and the cards of all of them
    /// do not fit in one packet.
    public static func batches(of uids: [String]) -> [[String]] {
        guard uids.isEmpty == false else { return [] }
        return stride(from: 0, to: uids.count, by: batchSize).map { start in
            Array(uids[start..<min(start + batchSize, uids.count)])
        }
    }

    /// Reads the list of contacts and their timestamps.
    ///
    /// The phone sends `uids`, a list of the ids it gave the contacts, and
    /// one field per id with the time the contact last changed.
    public static func parseUIDs(_ packet: NetworkPacket) -> [String] {
        guard let list = packet["uids"]?.arrayValue else { return [] }
        return list.compactMap { value in
            // The phone sends the ids as strings.
            if let text = value.stringValue, text.isEmpty == false { return text }
            // Another client sends them as objects with an id in them.
            guard let fields = value.objectValue,
                  let uid = fields["uid"]?.stringValue,
                  uid.isEmpty == false
            else { return nil }
            return uid
        }
    }

    /// The time each contact last changed.
    ///
    /// The phone sends one field per contact, with the contact's id as the
    /// name of the field and the time it changed as the value.
    public static func parseTimestamps(_ packet: NetworkPacket) -> [String: Int] {
        var timestamps: [String: Int] = [:]
        for uid in parseUIDs(packet) {
            guard case .number(let value) = packet[uid] else { continue }
            timestamps[uid] = Int(value)
        }
        return timestamps
    }

    /// Reads the vCards the phone sent.
    ///
    /// The phone sends one field per contact, with the contact's id as the
    /// name of the field and the card as the text. Another client sends the
    /// cards in a list, each with the id and the card in it.
    public static func parseVCards(_ packet: NetworkPacket) -> [PhoneContact] {
        var contacts: [PhoneContact] = []

        // The cards the phone sent, one field per contact.
        for uid in parseUIDs(packet) {
            guard let card = vCardText(packet[uid]) else { continue }
            contacts.append(PhoneContact(
                uid: uid,
                name: name(in: card),
                numbers: numbers(in: card),
                timestamp: revision(in: card)
            ))
        }
        if contacts.isEmpty == false { return contacts }

        // The cards another client sent, in a list.
        guard let list = packet["vCards"]?.arrayValue else { return [] }
        for value in list {
            guard let fields = value.objectValue,
                  let uid = fields["uid"]?.stringValue,
                  let card = vCardText(fields["vCard"])
            else { continue }
            contacts.append(PhoneContact(
                uid: uid,
                name: name(in: card),
                numbers: numbers(in: card),
                timestamp: revision(in: card)
            ))
        }
        return contacts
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
    ///
    /// The field name is followed by a colon or by its parameters, so
    /// `NOTE` is not the `N` of a name.
    private static func firstValue(_ field: String, in card: String) -> String? {
        for line in card.split(whereSeparator: \.isNewline) {
            let upper = line.uppercased()
            guard upper.hasPrefix(field) else { continue }
            let after = line.index(line.startIndex, offsetBy: field.count)
            guard after < line.endIndex else { continue }
            let mark = line[after]
            guard mark == ":" || mark == ";" else { continue }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty == false { return value }
        }
        return nil
    }

    /// The time the contact last changed, from the `REV` line of the card.
    ///
    /// The phone writes the time in milliseconds since the epoch, the same
    /// time it gives in the list of contacts.
    private static func revision(in card: String) -> Int {
        guard let text = firstValue("REV", in: card) else { return 0 }
        return Int(text) ?? 0
    }
}
