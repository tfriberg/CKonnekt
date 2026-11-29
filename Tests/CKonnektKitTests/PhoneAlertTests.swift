import Foundation
import Testing

@testable import CKonnektKit

@Suite("Phone alert")
struct PhoneAlertTests {
    /// The packet the phone sends when an app posts an alert.
    private func packet(body: [String: JSONValue]) -> NetworkPacket {
        NetworkPacket(type: .notification, body: body)
    }

    @Test("An alert from the phone is read")
    func readsAnAlert() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("0|app.telegram|4|null|10088"),
            "appName": .string("Telegram"),
            "title": .string("Ada"),
            "text": .string("Are we still on for tonight?"),
            "time": .string("1795108634821"),
            "isClearable": .bool(true),
            "silent": .bool(false),
            "actions": .array([.string("Reply"), .string("Mark as read")]),
            "requestReplyId": .string("reply-1"),
        ])))

        #expect(alert.id == "0|app.telegram|4|null|10088")
        #expect(alert.appName == "Telegram")
        #expect(alert.title == "Ada")
        #expect(alert.text == "Are we still on for tonight?")
        #expect(alert.actionTitles == ["Reply", "Mark as read"])
        #expect(alert.replyId == "reply-1")
        #expect(alert.isClearable)
        #expect(alert.isSilent == false)
        #expect(alert.isCancelled == false)
    }

    /// The phone sends the time as a string of milliseconds. Some clients
    /// send it as a number.
    @Test("The time of the alert is read")
    func readsTheTime() throws {
        let fromString = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "time": .string("1795108634821"),
        ])))
        #expect(fromString.timestamp == Date(timeIntervalSince1970: 1795108634.821))

        let fromNumber = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "time": .number(1795108634821),
        ])))
        #expect(fromNumber.timestamp == Date(timeIntervalSince1970: 1795108634.821))
    }

    /// An alert without a time still reads, it just has no time.
    @Test("An alert without a time reads")
    func readsAnAlertWithoutATime() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "appName": .string("Clock"),
        ])))
        #expect(alert.timestamp == nil)
        #expect(alert.appName == "Clock")
    }

    /// A dismissed alert comes back with the cancel flag set. The app
    /// takes it away instead of showing it.
    @Test("A dismissed alert is read as dismissed")
    func readsADismissedAlert() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "isCancel": .bool(true),
        ])))
        #expect(alert.isCancelled)
    }

    /// An alert without an id cannot be told apart from the others, so it
    /// is not read.
    @Test("An alert without an id is not read")
    func refusesAnAlertWithoutAnId() {
        #expect(PhoneAlert.parse(packet(body: ["appName": .string("Clock")])) == nil)
        #expect(PhoneAlert.parse(packet(body: ["id": .string("")])) == nil)
    }

    /// A packet of another kind is not an alert.
    @Test("A packet of another kind is not an alert")
    func refusesAnotherKindOfPacket() {
        let battery = NetworkPacket(type: .battery, body: ["currentCharge": .number(74)])
        #expect(PhoneAlert.parse(battery) == nil)
    }

    /// The phone names the icon that belongs to an alert.
    @Test("The notification icon hash is read")
    func readsTheIconHash() throws {
        let hash = "5d41402abc4b2a76b9719d911017c592"
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "payloadHash": .string(hash),
        ])))
        #expect(alert.payloadHash == hash)
    }

    /// The conversation of a message comes with the alert.
    ///
    /// The phone sends the messages as objects, each with a `sender` and a
    /// `content`. Both reference clients read them that way.
    @Test("The conversation of a message is read")
    func readsTheConversation() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "conversation": .array([
                .object(["sender": .string("Ada"), "content": .string("hello")]),
                .object(["sender": .string("Ada"), "content": .string("are you there?")]),
            ]),
        ])))
        #expect(alert.conversation == [
            ConversationMessage(sender: "Ada", content: "hello"),
            ConversationMessage(sender: "Ada", content: "are you there?"),
        ])
        #expect(alert.isConversation)
        #expect(alert.isGroupConversation == false)
    }

    /// A client that sends plain strings is still read.
    @Test("A conversation of plain strings is read")
    func readsAPlainStringConversation() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "conversation": .array([.string("Ada: hello")]),
        ])))
        #expect(alert.conversation == [ConversationMessage(sender: "", content: "Ada: hello")])
    }

    /// A group chat is named after the group.
    @Test("The name of the group is read")
    func readsTheGroupName() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "title": .string("Weekend plans"),
            "groupName": .string("Weekend plans"),
            "conversation": .array([
                .object(["sender": .string("Ada"), "content": .string("hello")]),
            ]),
        ])))
        #expect(alert.groupName == "Weekend plans")
        #expect(alert.isGroupConversation)
        #expect(alert.displayTitle == "Weekend plans")
    }

    /// A chat with one person is named after the title.
    @Test("A chat with one person keeps the title")
    func keepsTheTitleForOneOnOne() throws {
        let alert = try #require(PhoneAlert.parse(packet(body: [
            "id": .string("one"),
            "title": .string("Ada"),
        ])))
        #expect(alert.displayTitle == "Ada")
        #expect(alert.groupName.isEmpty)
    }
}
