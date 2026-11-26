import Foundation
import Testing
@testable import CKonnektKit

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
                    "vCard": .array([.string("BEGIN:VCARD"), .string("FN:Jordan Sample"), .string("TEL:202-555-0100")]),
                ]),
            ]),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Jordan Sample")
        #expect(contact.number == "202-555-0100")
    }

    @Test("A card without a full name falls back to its parts")
    func nameFromParts() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "vCards": .array([
                .object(["uid": .string("uid-3"), "vCard": .string("N:Sample;Alex;;;\nTEL:2025550100")]),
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
                .object(["uid": .string("uid-6"), "vCard": .string("NOTE:Met at the fair\nTEL:2025550100")]),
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

@Suite("The names the phone writes")
struct VCardTests {
    /// The card the phone sends for a name with letters outside plain
    /// ASCII. The name and the number are made up.
    private static let escapedCard = """
    BEGIN:VCARD
    VERSION:2.1
    N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:;=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74;;;
    FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74
    TEL;PREF:202-555-0100
    END:VCARD
    """

    @Test("A name the phone writes escaped is read as text")
    func escapedName() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-escaped")]),
            "uid-escaped": .string(Self.escapedCard),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Blåbärshuset")
        #expect(contact.number == "202-555-0100")
    }

    @Test("The name is the person's, not a row of escapes")
    func escapedNameText() throws {
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-escaped")]),
            "uid-escaped": .string(Self.escapedCard),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name.contains("=") == false)
        #expect(contact.name == "Blåbärshuset")
    }

    @Test("A name in another character set is read in that character set")
    func latinName() throws {
        // "Asa" in ISO-8859-1, the way the phone writes it when the name
        // fits in one byte per letter.
        let card = """
        BEGIN:VCARD
        VERSION:2.1
        FN;CHARSET=ISO-8859-1;ENCODING=QUOTED-PRINTABLE:=41=73=61
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-latin")]),
            "uid-latin": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Asa")
    }

    @Test("A name that is not escaped is left as it is")
    func plainName() throws {
        let card = """
        BEGIN:VCARD
        VERSION:2.1
        FN:Alex Sample
        N:Sample;Alex;;;
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-plain")]),
            "uid-plain": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Alex Sample")
    }

    @Test("The parts of a name are read when there is no full name")
    func escapedParts() throws {
        let card = """
        BEGIN:VCARD
        VERSION:2.1
        N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=53=61=6D=70=6C=65;=41=6C=65=78;;;
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-parts")]),
            "uid-parts": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Alex Sample")
    }

    @Test("A folded line does not hide the rest of the card")
    func foldedCard() throws {
        let card = """
        BEGIN:VCARD
        VERSION:2.1
        N:Sample;Nora;;;
        FN:Nora Sample
        PHOTO;ENCODING=BASE64;JPEG:/9j/4AAQSkZJRgABAQAAAQABAAD/4gHYSUNDX1BST0ZJTEU
         AAQEAAAHIAAAAAAQwAABtbnRyUkdCIFhZWiAH4AABAAEAAAAAAABhY3NwAAAAAAAAAAAAAAAA
        TEL;PREF:+1 202 555 0100
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-folded")]),
            "uid-folded": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Nora Sample")
        #expect(contact.number == "+1 202 555 0100")
    }

    @Test("A note is not the name of the contact")
    func noteIsNotAName() throws {
        let card = """
        BEGIN:VCARD
        VERSION:2.1
        NOTE:Met at the fair
        TEL:202-555-0100
        END:VCARD
        """
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-note")]),
            "uid-note": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name.isEmpty)
        #expect(contact.number == "202-555-0100")
    }

    @Test("A soft line break is not part of the name")
    func softBreak() {
        let bytes = VCardText.quotedPrintableBytes("=41=6C=65=78=")
        #expect(VCardText.string(from: bytes, charset: "UTF-8") == "Alex")
    }

    @Test("The card the phone sends, with its carriage returns, is read")
    func cardWithCarriageReturns() throws {
        // The phone ends its lines with a carriage return and a line feed.
        // In Swift those two are one character, so a reader that splits on
        // a line feed alone sees the whole card as one line.
        let card = "BEGIN:VCARD\r\nVERSION:2.1\r\nN:Sample;Sam;;;\r\nFN:Sam Sample\r\n"
            + "PHOTO;ENCODING=BASE64;JPEG:/9j/4AAQSkZJRgABAQAAAQABAAD/4gHYSUNDX1BST0ZJTEU\r\n"
            + " AAQEAAAHIAAAAAAQwAABtbnRyUkdCIFhZWiAH4AABAAEAAAAAAABhY3NwAAAAAAAAAAAAAAAA\r\n"
            + "X-KDECONNECT-ID-DEV-EAC697F88F124591C7AC534EF73CA3291C165C:uid-1\r\n"
            + "REV:1784738170232\r\nEND:VCARD"
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-1")]),
            "uid-1": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Sam Sample")
        #expect(contact.timestamp == 1_784_738_170_232)
    }

    @Test("A folded photograph does not swallow the rest of the card")
    func foldedPhotograph() throws {
        let card = "BEGIN:VCARD\r\nVERSION:2.1\r\nFN:Sam Sample\r\n"
            + "PHOTO;ENCODING=BASE64;JPEG:/9j/4AAQSkZJRgABAQAAAQABAAD/4gHYSUNDX1BST0ZJTEU\r\n"
            + " AAQEAAAHIAAAAAAQwAABtbnRyUkdCIFhZWiAH4AABAAEAAAAAAABhY3NwAAAAAAAAAAAAAAAA\r\n"
            + "TEL;PREF:+1 202 555 0100\r\nEND:VCARD"
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-photo")]),
            "uid-photo": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Sam Sample")
        #expect(contact.number == "+1 202 555 0100")
    }

    @Test("A name written over two lines is read whole")
    func nameOverTwoLines() throws {
        // The phone cuts a long quoted-printable value with a "=" at the
        // end of the line, and the value goes on in the next line.
        let card = "BEGIN:VCARD\r\nVERSION:2.1\r\n"
            + "FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=C3=85=74=65=72=76=69=6E=6E=69=6E=67=73=63=65=6E=74=72=61=6C=20=53=C3=\r\n"
            + "=B6=64=72=61=20=4D=C3=A5=6C=65\r\n"
            + "TEL;PREF:08-123 456\r\nEND:VCARD"
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-two-lines")]),
            "uid-two-lines": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "Återvinningscentral Södra Måle")
        #expect(contact.number == "08-123 456")
    }

    @Test("A name written over three lines is read whole")
    func nameOverThreeLines() throws {
        let card = "BEGIN:VCARD\r\nVERSION:2.1\r\n"
            + "FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=41=42=43=\r\n"
            + "=44=45=46=\r\n"
            + "=47=48=49\r\nEND:VCARD"
        let packet = NetworkPacket(type: .contactsResponseVCards, body: [
            "uids": .array([.string("uid-three-lines")]),
            "uid-three-lines": .string(card),
        ])
        let contact = try #require(ContactPackets.parseVCards(packet).first)
        #expect(contact.name == "ABCDEFGHI")
    }
}

@Suite("The same number in different ways")
struct PhoneNumberTests {
    @Test("A national number and the same number with a country code are one")
    func nationalAndInternational() {
        #expect(PhoneNumber.same("02025550101", "+12025550101"))
        #expect(PhoneNumber.same("+12025550101", "02025550101"))
        #expect(PhoneNumber.same("0202-555-0195", "+1 202 555 0195"))
    }

    @Test("The 00 in front of a country code is an international prefix")
    func internationalPrefix() {
        #expect(PhoneNumber.same("0012025550101", "+12025550101"))
        #expect(PhoneNumber.normalized("0012025550101") == "12025550101")
    }

    @Test("Two numbers with different country codes are two numbers")
    func differentCountries() {
        #expect(PhoneNumber.same("+12025550101", "+447700900001") == false)
        #expect(PhoneNumber.same("02025550101", "02025550102") == false)
    }

    @Test("The number with a country code is the one to show")
    func preferred() {
        #expect(PhoneNumber.preferred("02025550101", "+12025550101") == "+12025550101")
        #expect(PhoneNumber.preferred("+12025550101", "02025550101") == "+12025550101")
        #expect(PhoneNumber.preferred("", "02025550101") == "02025550101")
    }

    @Test("The name a service gives its messages is not a number")
    func serviceName() {
        #expect(PhoneNumber.same("Telegram", "Telegram"))
        #expect(PhoneNumber.same("Telegram", "Signal") == false)
        #expect(PhoneNumber.same("Telegram", "+12025550101") == false)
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
        #expect(DialAction.cleaned("202-555-0100") == "2025550100")
        #expect(DialAction.cleaned("(202) 555.01.00") == "2025550100")
    }

    @Test("A contact without a number cannot be dialled")
    func noNumber() {
        #expect(DialAction.url(for: "") == nil)
        #expect(DialAction.url(for: "   ") == nil)
        #expect(DialAction.url(for: "no number here") == nil)
    }
}
