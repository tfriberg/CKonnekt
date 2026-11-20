import Foundation
import Testing
@testable import OsxConnectKit

@Suite("SMS conversations")
struct SmsConversationsTests {
    @Test("A conversation keeps its thread id, name and snippet")
    func parsesConversation() throws {
        let packet = NetworkPacket(type: .smsRequestConversations, body: [
            "conversations": .array([
                .object([
                    "threadId": .number(42),
                    "address": .string("+1 202 555 0100"),
                    "contactName": .string("Alex"),
                    "snippet": .string("Bring the good bread"),
                    "date": .number(1_700_000_000_000),
                    "read": .number(0),
                ]),
            ]),
        ])

        let conversations = SmsConversation.parse(packet)
        #expect(conversations.count == 1)
        let conversation = try #require(conversations.first)
        #expect(conversation.threadId == "42")
        #expect(conversation.title == "Alex")
        #expect(conversation.snippet == "Bring the good bread")
        #expect(conversation.unreadCount == 1)
        #expect(conversation.date?.timeIntervalSince1970 == 1_700_000_000)
    }

    @Test("A number without a contact name is the title")
    func titleFallsBackToTheNumber() {
        let conversation = SmsConversation(threadId: "7", address: "+1 202 555 0101")
        #expect(conversation.title == "+1 202 555 0101")
    }

    @Test("A conversation without a thread id is left out")
    func skipsThreadWithoutId() {
        let packet = NetworkPacket(type: .smsRequestConversations, body: [
            "conversations": .array([
                .object(["snippet": .string("No thread")]),
                .object(["threadId": .string("9")]),
            ]),
        ])
        #expect(SmsConversation.parse(packet).map(\.threadId) == ["9"])
    }

    @Test("A read conversation has nothing unread")
    func readConversation() {
        let packet = NetworkPacket(type: .smsRequestConversations, body: [
            "conversations": .array([
                .object(["threadId": .string("1"), "read": .bool(true)]),
                .object(["threadId": .string("2"), "unread": .number(3)]),
            ]),
        ])
        let unread = SmsConversation.parse(packet).map(\.unreadCount)
        #expect(unread == [0, 3])
    }

    @Test("Conversations are ordered by their newest message, newest first")
    func ordersByNewestMessage() {
        let conversations = [
            SmsConversation(threadId: "old", date: Date(timeIntervalSince1970: 100)),
            SmsConversation(threadId: "new", date: Date(timeIntervalSince1970: 300)),
            SmsConversation(threadId: "mid", date: Date(timeIntervalSince1970: 200)),
            SmsConversation(threadId: "none", date: nil),
        ]
        let ordered = conversations.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        #expect(ordered.map(\.threadId) == ["new", "mid", "old", "none"])
    }

    @Test("A packet with no conversations is empty, not a crash")
    func emptyPacket() {
        #expect(SmsConversation.parse(NetworkPacket(type: .smsRequestConversations)).isEmpty)
    }
}

@Suite("SMS messages")
struct SmsMessagesTests {
    private func messagePacket(_ message: [String: JSONValue]) -> NetworkPacket {
        NetworkPacket(type: .smsMessages, body: [
            "version": .number(2),
            "messages": .array([.object(message)]),
        ])
    }

    @Test("A received message is read with its body, thread and date")
    func parsesReceivedMessage() throws {
        let packet = messagePacket([
            "_id": .number(11),
            "threadId": .number(42),
            "address": .string("+1 202 555 0100"),
            "body": .string("Are you coming?"),
            "date": .number(1_700_000_000_000),
            "event": .number(0),
            "read": .number(0),
            "subscriptionId": .number(1),
        ])
        let message = try #require(SmsMessage.parse(packet).first)
        #expect(message.id == "11")
        #expect(message.threadId == "42")
        #expect(message.address == "+1 202 555 0100")
        #expect(message.body == "Are you coming?")
        #expect(message.isOutgoing == false)
        #expect(message.isRead == false)
        #expect(message.subscriptionId == "1")
        #expect(message.date?.timeIntervalSince1970 == 1_700_000_000)
    }

    @Test("A message with event 1 went out")
    func outgoingMessage() {
        let packet = messagePacket(["body": .string("Yes"), "event": .number(1)])
        #expect(SmsMessage.parse(packet).first?.isOutgoing == true)
    }

    @Test("A phone that only sends type still says which way it went")
    func typeAsFallback() {
        let sent = messagePacket(["body": .string("Yes"), "type": .number(2)])
        let received = messagePacket(["body": .string("No"), "type": .number(1)])
        #expect(SmsMessage.parse(sent).first?.isOutgoing == true)
        #expect(SmsMessage.parse(received).first?.isOutgoing == false)
    }

    @Test("Addresses sent as objects are read too")
    func addressesAsObjects() {
        let packet = messagePacket([
            "body": .string("Hi"),
            "addresses": .array([.object(["address": .string("+1 202 555 0101")])]),
        ])
        #expect(SmsMessage.parse(packet).first?.address == "+1 202 555 0101")
    }

    @Test("The packet's thread id is used when the message has none")
    func threadIdFromPacket() {
        var packet = messagePacket(["body": .string("Hi")])
        packet["threadId"] = .number(7)
        #expect(SmsMessage.parse(packet).first?.threadId == "7")
    }

    @Test("An empty message list is empty, not a crash")
    func emptyList() {
        #expect(SmsMessage.parse(NetworkPacket(type: .smsMessages)).isEmpty)
    }

    @Test("A message body is shortened to three lines for the list preview")
    func previewTruncates() {
        let body = "One\nTwo\nThree\nFour\nFive"
        #expect(SmsPreview.preview(body) == "One\nTwo\nThree…")
        #expect(SmsPreview.preview("One\nTwo") == "One\nTwo")
        #expect(SmsPreview.preview("   ") == "")
    }
}

@Suite("SMS requests")
struct SmsRequestsTests {
    @Test("A conversation request carries the thread id as a number")
    func conversationRequest() {
        let packet = SmsRequests.conversation(threadId: "42")
        #expect(packet.type == NetworkPacket.PacketType.smsRequestConversation.rawValue)
        #expect(packet["threadId"] == .number(42))
    }

    @Test("A thread id that is text stays text")
    func textThreadId() {
        #expect(SmsRequests.threadIdValue("thread-anna") == .string("thread-anna"))
    }

    @Test("Sending one text posts one message with event 1 and the thread")
    func sendPacket() throws {
        let packet = SmsRequests.send(threadId: "42", address: "+1 202 555 0100", body: "Hello")
        #expect(packet.type == NetworkPacket.PacketType.smsMessages.rawValue)
        #expect(packet["version"] == .number(2))

        let messages = try #require(packet["messages"]?.arrayValue)
        #expect(messages.count == 1)
        let message = try #require(messages.first?.objectValue)
        #expect(message["body"] == .string("Hello"))
        #expect(message["event"] == .number(1))
        #expect(message["threadId"] == .number(42))
        #expect(message["addresses"] == .array([.object(["address": .string("+1 202 555 0100")])]))
    }

    @Test("The send packet can be read back as the message that went out")
    func roundTrip() throws {
        let packet = SmsRequests.send(threadId: "42", address: "+1 202 555 0100", body: "Hello")
        let echoed = try #require(SmsMessage.parse(packet).first)
        #expect(echoed.body == "Hello")
        #expect(echoed.threadId == "42")
        #expect(echoed.isOutgoing)
    }

    @Test("An empty message is not sent")
    func emptyMessage() {
        #expect(SmsCompose.canSend("") == false)
        #expect(SmsCompose.canSend("   \n ") == false)
        #expect(SmsCompose.canSend("Hello"))
        #expect(SmsCompose.body("  Hello  ") == "Hello")
    }
}
