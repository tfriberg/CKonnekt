import Foundation
import Testing

@testable import CKonnektKit

@Suite("Verification codes")
struct VerificationCodeTests {
    @Test("A block of four to ten digits is a likely code")
    func likelyCodeLengths() {
        #expect(VerificationCode.find(in: "Code 1234") == "1234")
        #expect(VerificationCode.find(in: "Code 1234567890") == "1234567890")
        #expect(VerificationCode.find(in: "Code 123") == nil)
        #expect(VerificationCode.find(in: "Code 12345678901") == nil)
    }

    @Test("A code needs its own word boundary")
    func wordBoundaries() {
        #expect(VerificationCode.find(in: "Code: 482193") == "482193")
        #expect(VerificationCode.find(in: "Code482193") == nil)
        #expect(VerificationCode.find(in: "482193.") == "482193")
    }

    @Test("The invisible separator between digits is removed")
    func invisibleSeparator() {
        let text = "Code 4\u{2063}8\u{2063}2\u{2063}1\u{2063}9\u{2063}3"
        #expect(VerificationCode.find(in: text) == "482193")
    }

    @Test("The code in an action is preferred")
    func actionCodeIsPreferred() throws {
        let packet = NetworkPacket(type: .notification, body: [
            "id": .string("code-alert"),
            "title": .string("Use 111111"),
            "text": .string("Your code is 222222"),
            "actions": .array([.string("Copy 333333")]),
            "conversation": .array([
                .object(["sender": .string("Ada"), "content": .string("Earlier: 444444")]),
            ]),
        ])
        let alert = try #require(PhoneAlert.parse(packet))

        #expect(VerificationCode.find(in: alert) == "333333")
    }

    @Test("The title, body, and conversation are checked in order")
    func codeLocations() {
        let earlier = ConversationMessage(sender: "Ada", content: "Code 333333")
        #expect(VerificationCode.find(title: "Code 111111") == "111111")
        #expect(VerificationCode.find(text: "Code 222222") == "222222")
        #expect(VerificationCode.find(conversation: [earlier]) == "333333")
        #expect(VerificationCode.find(title: "Title", text: "Code 222222", conversation: [earlier]) == "222222")
        #expect(VerificationCode.find(title: "Title", text: "Body", conversation: [earlier]) == "333333")
    }
}
