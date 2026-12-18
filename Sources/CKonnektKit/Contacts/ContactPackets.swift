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
            contacts.append(contact(uid: uid, card: card))
        }
        if contacts.isEmpty == false { return contacts }

        // The cards another client sent, in a list.
        guard let list = packet["vCards"]?.arrayValue else { return [] }
        for value in list {
            guard let fields = value.objectValue,
                  let uid = fields["uid"]?.stringValue,
                  let card = vCardText(fields["vCard"])
            else { continue }
            contacts.append(contact(uid: uid, card: card))
        }
        return contacts
    }

    /// One contact, read from one card.
    private static func contact(uid: String, card: String) -> PhoneContact {
        let properties = VCard.properties(in: card)
        return PhoneContact(
            uid: uid,
            name: name(in: properties),
            numbers: numbers(in: properties),
            timestamp: revision(in: properties)
        )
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
    ///
    /// The phone writes a name with letters outside plain ASCII
    /// quoted-printable, so the name is read the way the phone meant it and
    /// not as a row of `=53=C3=B6`.
    private static func name(in properties: [VCardProperty]) -> String {
        if let full = properties.first(where: { $0.name == "FN" })?.value, full.isEmpty == false {
            return full
        }
        guard let property = properties.first(where: { $0.name == "N" }) else { return "" }
        // The parts of a name are separated by semicolons. The phone leaves
        // the separators plain, so the parts are taken apart before each
        // one is decoded.
        let parts = property.rawValue
            .split(separator: ";", omittingEmptySubsequences: false)
            .map { VCardText.decode(String($0), parameters: property.parameters) }
        let names = parts.count > 1 ? parts : splitDecoded(parts.first ?? "")
        let family = names.count > 0 ? names[0] : ""
        let given = names.count > 1 ? names[1] : ""
        return [given, family]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: " ")
    }

    /// The parts of a name, when the phone wrote the whole value as one
    /// escaped piece.
    private static func splitDecoded(_ value: String) -> [String] {
        value.contains(";")
            ? value.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            : [value]
    }

    /// The numbers in a vCard.
    private static func numbers(in properties: [VCardProperty]) -> [String] {
        properties
            .filter { $0.name == "TEL" }
            .compactMap { property in
                var value = property.value.trimmingCharacters(in: .whitespaces)
                // A type after the number is dropped.
                if let semicolon = value.firstIndex(of: ";") { value = String(value[..<semicolon]) }
                return value.isEmpty ? nil : value
            }
    }

    /// The time the contact last changed, from the `REV` line of the card.
    ///
    /// The phone writes the time in milliseconds since the epoch, the same
    /// time it gives in the list of contacts.
    private static func revision(in properties: [VCardProperty]) -> Int {
        guard let text = properties.first(where: { $0.name == "REV" })?.value else { return 0 }
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }
}
