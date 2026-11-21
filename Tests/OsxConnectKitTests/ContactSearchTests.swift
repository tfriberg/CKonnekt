import Foundation
import Testing
@testable import OsxConnectKit

@Suite("Looking up a recipient")
struct ContactSearchTests {
    private let contacts: [ContactEntry] = [
        ContactEntry(id: "anna", name: "Alex Sample", numbers: ["+1 202 555 0100"]),
        ContactEntry(id: "asa", name: "Asa Sample", numbers: ["+1 202 555 0102"]),
        ContactEntry(id: "reception", name: "Reception", numbers: []),
        ContactEntry(id: "anders", name: "Casey Sample", numbers: ["+1 202 555 0103", "+1 202 555 0104"]),
        ContactEntry(id: "telegram", name: "Telegram", numbers: ["+1 202 555 0198"]),
    ]

    @Test("A name finds the contact")
    func findsByName() throws {
        let found = try #require(ContactSearch.suggestions(query: "anna", in: contacts).first)
        #expect(found.id == "anna")
        #expect(found.name == "Alex Sample")
        #expect(found.number == "+1 202 555 0100")
    }

    @Test("A name is found without its accents and its case")
    func foldsTheName() throws {
        let found = try #require(ContactSearch.suggestions(query: "asa", in: contacts).first)
        #expect(found.id == "asa")
        #expect(found.name == "Asa Sample")
    }

    @Test("A word of the name is enough")
    func findsBySecondWord() throws {
        let found = try #require(ContactSearch.suggestions(query: "sample", in: contacts).first)
        #expect(found.name.localizedCaseInsensitiveContains("sample"))
    }

    @Test("A name that starts with the word comes before one that has it inside")
    func startsBeforeContains() throws {
        let withSample = contacts + [ContactEntry(id: "sample", name: "Sample Alex", numbers: ["+1 202 555 0196"])]
        let found = try #require(ContactSearch.suggestions(query: "sample", in: withSample).first)
        #expect(found.id == "sample")
    }

    @Test("A number finds the contact")
    func findsByNumber() throws {
        let found = try #require(ContactSearch.suggestions(query: "555 04 56", in: contacts).first)
        #expect(found.id == "anders")
        #expect(found.number == "+1 202 555 0103")
    }

    @Test("A number written the way it is dialled finds the contact")
    func findsByNationalNumber() throws {
        let found = try #require(ContactSearch.suggestions(query: "02025550100", in: contacts).first)
        #expect(found.id == "anna")
    }

    @Test("A number written with a country code finds the contact")
    func findsByInternationalNumber() throws {
        let national = [ContactEntry(id: "national", name: "Morgan", numbers: ["0700000001"])]
        let found = try #require(ContactSearch.suggestions(query: "+46700000001", in: national).first)
        #expect(found.id == "national")
    }

    @Test("A name fits better than a number that only shares a few digits")
    func nameBeatsLooseNumber() throws {
        let book = [
            ContactEntry(id: "anna", name: "Alex Sample", numbers: ["+1 202 555 0100"]),
            ContactEntry(id: "digits", name: "Morgan", numbers: ["+1 202 555 0192"]),
        ]
        let found = try #require(ContactSearch.suggestions(query: "anna", in: book).first)
        #expect(found.id == "anna")
    }

    @Test("The start of a number finds the numbers that begin with it")
    func findsByTheStartOfANumber() throws {
        let book = [ContactEntry(id: "mobile", name: "Morgan", numbers: ["+12025550100"])]
        let found = try #require(ContactSearch.suggestions(query: "070", in: book).first)
        #expect(found.id == "mobile")
    }

    @Test("A number that only ends with the digits is not one that begins with them")
    func theStartIsNotTheEnd() {
        let book = [ContactEntry(id: "landline", name: "Sample Store", numbers: ["415-555-0123"])]
        #expect(ContactSearch.suggestions(query: "070", in: book).isEmpty)
    }

    @Test("A number with a country code is found by the start it is dialled with")
    func findsByTheStartWithACountryCode() throws {
        let book = [ContactEntry(id: "mobile", name: "Morgan", numbers: ["+1 202 555 0108"])]
        let found = try #require(ContactSearch.suggestions(query: "0705", in: book).first)
        #expect(found.id == "mobile")
    }

    @Test("One letter is not a search")
    func oneLetterIsNotEnough() {
        #expect(ContactSearch.suggestions(query: "a", in: contacts).isEmpty)
    }

    @Test("Two digits are not a search")
    func twoDigitsAreNotEnough() {
        #expect(ContactSearch.suggestions(query: "07", in: contacts).isEmpty)
    }

    @Test("An empty field finds nobody")
    func emptyQueryFindsNobody() {
        #expect(ContactSearch.suggestions(query: "", in: contacts).isEmpty)
        #expect(ContactSearch.suggestions(query: "   ", in: contacts).isEmpty)
    }

    @Test("The best fit comes first")
    func bestFirst() throws {
        let found = try #require(ContactSearch.suggestions(query: "anna", in: contacts).first)
        #expect(found.score >= (ContactSearch.suggestions(query: "anna", in: contacts).last?.score ?? 0))
    }

    @Test("A contact without a number is not offered")
    func noNumberIsNotOffered() {
        let found = ContactSearch.suggestions(query: "reception", in: contacts)
        #expect(found.isEmpty)
    }

    @Test("The list is short")
    func shortList() {
        let many = (0..<40).map { index in
            ContactEntry(id: "c\(index)", name: "Morgan \(index)", numbers: ["+46 70 000 00 \(index)"])
        }
        let found = ContactSearch.suggestions(query: "kalle", in: many, limit: 6)
        #expect(found.count == 6)
    }

    @Test("The whole list is shorter than the limit")
    func shortBook() {
        let found = ContactSearch.suggestions(query: "anna", in: contacts, limit: 20)
        #expect(found.count == 1)
    }

    @Test("The Mac user's own contact comes first among common surnames")
    func preferredContactComesFirst() throws {
        let family = [
            ContactEntry(id: "pia", name: "Alice Sample", numbers: ["+1 202 555 0101"]),
            ContactEntry(id: "hans", name: "Bob Sample", numbers: ["+1 202 555 0102"]),
            ContactEntry(id: "lena", name: "Carol Sample", numbers: ["+1 202 555 0103"]),
            ContactEntry(id: "bernt", name: "David Sample", numbers: ["+1 202 555 0104"]),
            ContactEntry(id: "marie", name: "Emma Sample", numbers: ["+1 202 555 0105"]),
            ContactEntry(id: "user", name: "Alex Sample", numbers: ["+46 70 000 00 01"]),
            ContactEntry(id: "marina", name: "Greta Sample", numbers: ["+1 202 555 0107"]),
        ]

        let found = ContactSearch.suggestions(
            query: "sample",
            in: family,
            limit: 6,
            preferredName: "Alex Sample"
        )

        #expect(found.first?.id == "user")
        #expect(found.contains { $0.id == "user" })
    }

    @Test("The preferred contact is not offered when it does not match")
    func preferredContactStillHasToMatch() {
        let book = [
            ContactEntry(id: "anna", name: "Alex Sample", numbers: ["+1 202 555 0100"]),
            ContactEntry(id: "user", name: "Alex Sample", numbers: ["+46 70 000 00 01"]),
        ]

        let found = ContactSearch.suggestions(
            query: "anna",
            in: book,
            preferredName: "Alex Sample"
        )

        #expect(found.map(\.id) == ["anna"])
    }
}
