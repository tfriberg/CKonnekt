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
        #expect(cards.type == NetworkPacket.PacketType.contactsRequestVCardsByUIDs.rawValue)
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
}

@Suite("Dialling a contact")
struct DialActionTests {
    @Test("A number is dialled with a tel link")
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
