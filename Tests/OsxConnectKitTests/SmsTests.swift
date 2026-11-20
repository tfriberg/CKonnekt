import Foundation
import Testing
@testable import OsxConnectKit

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
            "thread_id": .number(42),
            "addresses": .array([.object(["address": .string("+1 202 555 0100")])]),
            "body": .string("Are you coming?"),
            "date": .number(1_700_000_000_000),
            "type": .number(1),
            "read": .number(0),
            "sub_id": .number(1),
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

    @Test("The phone says which way a message went with its type")
    func typeSaysTheDirection() {
        let inbox = messagePacket(["body": .string("No"), "type": .number(1)])
        let sent = messagePacket(["body": .string("Yes"), "type": .number(2)])
        let outbox = messagePacket(["body": .string("On the way"), "type": .number(4)])
        #expect(SmsMessage.parse(inbox).first?.isOutgoing == false)
        #expect(SmsMessage.parse(sent).first?.isOutgoing == true)
        #expect(SmsMessage.parse(outbox).first?.isOutgoing == true)
    }

    @Test("The event flag says nothing about the direction when the type is there")
    func eventIsNotTheDirection() {
        // Android sends event 1 for every text message, whichever way it went.
        let packet = messagePacket([
            "body": .string("Are you coming?"),
            "event": .number(1),
            "type": .number(1),
        ])
        #expect(SmsMessage.parse(packet).first?.isOutgoing == false)
    }

    @Test("A phone that leaves out the type still says which way it went")
    func eventAsFallback() {
        let sent = messagePacket(["body": .string("Yes"), "event": .number(1)])
        let received = messagePacket(["body": .string("No"), "event": .number(0)])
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

    @Test("The thread id is read from the field the phone uses")
    func threadIdFromPhone() {
        let packet = messagePacket(["body": .string("Hi"), "thread_id": .number(7)])
        #expect(SmsMessage.parse(packet).first?.threadId == "7")
    }

    @Test("The packet's thread id is used when the message has none")
    func threadIdFromPacket() {
        var packet = messagePacket(["body": .string("Hi")])
        packet["thread_id"] = .number(7)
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
    @Test("The conversations are asked for with a packet that has no body")
    func conversationsRequest() {
        let packet = SmsRequests.conversations()
        #expect(packet.type == NetworkPacket.PacketType.smsRequestConversations.rawValue)
        #expect(packet.body.isEmpty)
    }

    @Test("A conversation is asked for by its thread id")
    func conversationRequest() {
        let packet = SmsRequests.conversation(threadId: "42")
        #expect(packet.type == NetworkPacket.PacketType.smsRequestConversation.rawValue)
        // The phone reads the thread id from threadID, with the capital D.
        #expect(packet["threadID"] == .number(42))
    }

    @Test("A thread id that is text stays text")
    func textThreadId() {
        #expect(SmsRequests.threadIdValue("thread-anna") == .string("thread-anna"))
    }

    @Test("A text goes out as a request with the body and the number")
    func sendPacket() throws {
        let packet = SmsRequests.send(address: "+1 202 555 0100", body: "Hello")
        #expect(packet.type == NetworkPacket.PacketType.smsRequest.rawValue)
        #expect(packet["version"] == .number(2))
        #expect(packet["messageBody"] == .string("Hello"))
        #expect(packet["addresses"] == .array([.object(["address": .string("+1 202 555 0100")])]))
        #expect(packet["phoneNumber"] == .string("+1 202 555 0100"))
    }

    @Test("The SIM to send from is named when the app knows it")
    func sendPacketWithSim() {
        let packet = SmsRequests.send(address: "+1 202 555 0100", body: "Hello", subscriptionId: "3")
        #expect(packet["subID"] == .number(3))
    }

    @Test("An empty message is not sent")
    func emptyMessage() {
        #expect(SmsCompose.canSend("") == false)
        #expect(SmsCompose.canSend("   \n ") == false)
        #expect(SmsCompose.canSend("Hello"))
        #expect(SmsCompose.body("  Hello  ") == "Hello")
    }
}
