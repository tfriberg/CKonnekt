import Foundation
import Testing
@testable import OsxConnectKit

@Suite("Contact packets")
struct ContactPacketsTests {
    @Test("The phone is asked for its contacts")
    func requests() {
        let all = ContactPackets.allUIDsAndTimestamps()
        #expect(all.type == NetworkPacket.PacketType.contactsRequestAllUIDsTimestamps.rawValue)

        let cards = ContactPackets.vCards(uids: ["uid-1", "uid-2"])
        #expect(cards.type == NetworkPacket.PacketType.contactsRequestVCardsByUID.rawValue)
        #expect(cards["uids"] == .array([.string("uid-1"), .string("uid-2")]))
    }

    @Test("The list of contact ids is read")
    func parseUIDs() {
        let packet = NetworkPacket(type: .contactsResponseUIDsTimestamps, body: [
            "uids": .array([
                .object(["uid": .string("uid-1"), "timestamp": .number(1_700_000_000_000)]),
                .object(["uid": .string("uid-2")]),
            ]),
        ])
        #expect(ContactPackets.parseUIDs(packet) == ["uid-1", "uid-2"])
    }

    @Test("The ids the phone sends as words are read")
    func parseUIDsAsWords() {
        // This is the shape the phone sends: the ids as words, and one
        // field per id with the time the contact last changed.
        let packet = NetworkPacket(type: .contactsResponseUIDsTimestamps, body: [
            "uids": .array([.string("uid-1"), .string("uid-2")]),
            "uid-1": .number(1_700_000_000_000),
            "uid-2": .number(1_700_000_000_001),
        ])
        #expect(ContactPackets.parseUIDs(packet) == ["uid-1", "uid-2"])
    }

    @Test("The cards the phone sends one field per contact are read")
    func parseVCardsFromThePhone() throws {
        let card = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Alex Sample
        N:Sample;Alex;;;
        TEL;TYPE=CELL:+1 202 555 0100
        TEL;TYPE=WORK:+1 202 555 0101
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-1")]),
            "uid-1": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.uid == "uid-1")
        #expect(contact.name == "Alex Sample")
        #expect(contact.numbers == ["+1 202 555 0100", "+1 202 555 0101"])
    }

    @Test("A vCard gives a name and a number")
    func parseVCard() throws {
        let card = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Alex Sample
        N:Sample;Alex;;;
        TEL;TYPE=CELL:+1 202 555 0100
        TEL;TYPE=WORK:+1 202 555 0101
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-1"), "vCard": .string(card)]),
            ]),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.uid == "uid-1")
        #expect(contact.name == "Alex Sample")
        #expect(contact.numbers == ["+1 202 555 0100", "+1 202 555 0101"])
        #expect(contact.number == "+1 202 555 0100")
    }

    @Test("A vCard sent as lines is read too")
    func parseVCardAsLines() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object([
                    "uid": .string("uid-2"),
                    "vCard": .array([.string("BEGIN:VCARD"), .string("FN:Jordan Sample"), .string("TEL:02025550100")]),
                ]),
            ]),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Jordan Sample")
        #expect(contact.number == "02025550100")
    }

    @Test("A card without a full name falls back to its parts")
    func nameFromParts() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-3"), "vCard": .string("N:Sample;Alex;;;\nTEL:070")]),
            ]),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Alex Sample")
    }

    @Test("A contact without a number has none")
    func contactWithoutNumber() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-4"), "vCard": .string("FN:No Phone")]),
            ]),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.number == nil)
    }

    @Test("A card says when the contact last changed")
    func cardTimestamp() throws {
        let card = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Alex Sample
        REV:1784738177003
        TEL:+1 202 555 0100
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-5")]),
            "uid-5": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.timestamp == 1_784_738_177_003)
    }

    @Test("A note is not the name of the contact")
    func noteIsNotAName() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-6"), "vCard": .string("NOTE:Met at the fair\nTEL:070")]),
            ]),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "")
    }

    @Test("The ids are asked for in batches")
    func batches() {
        let uids = (1...120).map { "uid-\($0)" }
        let batches = ContactPackets.batches(of: uids)
        #expect(batches.count == 3)
        #expect(batches.first?.count == 50)
        #expect(batches.last?.count == 20)
        #expect(batches.flatMap { $0 } == uids)
        #expect(ContactPackets.batches(of: []).isEmpty)
    }
}

@Suite("The same number in different ways")
struct PhoneNumberTests {
    @Test("A national number and the same number with a country code are one")
    func nationalAndInternational() {
        #expect(PhoneNumber.same("0700000001", "+46700000001"))
        #expect(PhoneNumber.same("+46700000001", "0700000001"))
        #expect(PhoneNumber.same("0700000001", "+46 70 000 00 01"))
    }

    @Test("The 00 in front of a country code is an international prefix")
    func internationalPrefix() {
        #expect(PhoneNumber.same("0046700000001", "+46700000001"))
        #expect(PhoneNumber.normalized("0046700000001") == "46700000001")
    }

    @Test("Two numbers with different country codes are two numbers")
    func differentCountries() {
        #expect(PhoneNumber.same("+46700000001", "+44700000001") == false)
        #expect(PhoneNumber.same("0700000001", "0700000002") == false)
    }

    @Test("The number with a country code is the one to show")
    func preferred() {
        #expect(PhoneNumber.preferred("0700000001", "+46700000001") == "+46700000001")
        #expect(PhoneNumber.preferred("+46700000001", "0700000001") == "+46700000001")
        #expect(PhoneNumber.preferred("", "0700000001") == "0700000001")
    }

    @Test("The name a service gives its messages is not a number")
    func serviceName() {
        #expect(PhoneNumber.same("Telegram", "Telegram"))
        #expect(PhoneNumber.same("Telegram", "Signal") == false)
        #expect(PhoneNumber.same("Telegram", "+46700000001") == false)
    }
}

@Suite("Dialling a contact")
struct DialActionTests {    @Test("A number is dialled with a tel link")
    func telLink() throws {
        let url = try #require(DialAction.url(for: "+12025550100"))
        #expect(url.scheme == "tel")
        #expect(url.absoluteString == "tel:+12025550100")
    }

    @Test("The punctuation people write numbers with is taken away")
    func cleaned() {
        #expect(DialAction.cleaned("+1 202 555 0100") == "+12025550100")
        #expect(DialAction.cleaned("02025550100") == "02025550100")
        #expect(DialAction.cleaned("(020) 2555.0100") == "02025550100")
    }

    @Test("A contact without a number cannot be dialled")
    func noNumber() {
        #expect(DialAction.url(for: "") == nil)
        #expect(DialAction.url(for: "   ") == nil)
        #expect(DialAction.url(for: "no number here") == nil)
    }
}
