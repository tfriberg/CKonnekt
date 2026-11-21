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

    @Test("An image attached to a message is read")
    func parsesAttachments() throws {
        let packet = messagePacket([
            "_id": .number(12),
            "thread_id": .number(42),
            "body": .string("Look at this"),
            "attachments": .array([
                .object([
                    "part_id": .number(77),
                    "mime_type": .string("image/jpeg"),
                    "encoded_thumbnail": .string("aW1hZ2U="),
                    "unique_identifier": .string("photo.jpg"),
                ]),
            ]),
        ])
        let message = try #require(SmsMessage.parse(packet).first)
        let attachment = try #require(message.attachments.first)
        #expect(message.attachments.count == 1)
        #expect(attachment.partId == 77)
        #expect(attachment.mimeType == "image/jpeg")
        #expect(attachment.encodedThumbnail == "aW1hZ2U=")
        #expect(attachment.uniqueIdentifier == "photo.jpg")
    }

    @Test("A picture can be the whole message")
    func parsesImageOnlyMessage() throws {
        let packet = messagePacket([
            "_id": .number(13),
            "thread_id": .number(42),
            "body": .string(""),
            "attachments": .array([
                .object([
                    "part_id": .number(78),
                    "mime_type": .string("image/png"),
                    "encoded_thumbnail": .string("aW1hZ2U="),
                    "unique_identifier": .string("photo.png"),
                ]),
            ]),
        ])
        let message = try #require(SmsMessage.parse(packet).first)
        #expect(message.body.isEmpty)
        #expect(message.attachments.count == 1)
        #expect(message.attachments.first?.uniqueIdentifier == "photo.png")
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

    @Test("A phone that leaves out the type says nothing about the direction")
    func eventIsNotTheDirection() {
        // Android sends event 1 for every text message, whichever way it
        // went: the flags are "this one has a text" and "this one has more
        // than one recipient". The type says the direction, so a message
        // without a type is taken to be one that came in.
        let packet = messagePacket(["body": .string("Are you coming?"), "event": .number(1)])
        #expect(SmsMessage.parse(packet).first?.isOutgoing == false)
    }

    @Test("The phone says what happened to a text it sent")
    func deliveryStateFromType() {
        let sent = messagePacket(["body": .string("Yes"), "type": .number(2)])
        let outbox = messagePacket(["body": .string("On the way"), "type": .number(4)])
        let queued = messagePacket(["body": .string("Queued"), "type": .number(6)])
        let failed = messagePacket(["body": .string("No signal"), "type": .number(5)])
        let inbox = messagePacket(["body": .string("No"), "type": .number(1)])
        #expect(SmsMessage.parse(sent).first?.deliveryState == "sent")
        #expect(SmsMessage.parse(outbox).first?.deliveryState == "sending")
        #expect(SmsMessage.parse(queued).first?.deliveryState == "sending")
        #expect(SmsMessage.parse(failed).first?.deliveryState == "failed")
        #expect(SmsMessage.parse(inbox).first?.deliveryState == nil)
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

    @Test("An attached image is asked for by its part id")
    func attachmentRequest() {
        let packet = SmsRequests.attachment(partId: 77, uniqueIdentifier: "photo.jpg")
        #expect(packet.type == NetworkPacket.PacketType.smsRequestAttachment.rawValue)
        #expect(packet["part_id"] == .number(77))
        #expect(packet["unique_identifier"] == .string("photo.jpg"))
        #expect(NetworkPacket.outgoingCapabilities.contains(NetworkPacket.PacketType.smsRequestAttachment.rawValue))
        #expect(NetworkPacket.incomingCapabilities.contains(NetworkPacket.PacketType.smsAttachmentFile.rawValue))
    }

    @Test("An empty message is not sent")
    func emptyMessage() {
        #expect(SmsCompose.canSend("") == false)
        #expect(SmsCompose.canSend("   \n ") == false)
        #expect(SmsCompose.canSend("Hello"))
        #expect(SmsCompose.body("  Hello  ") == "Hello")
    }
}

@Suite("SMS delivery")
struct SmsDeliveryTests {
    @Test("A text that is on its way keeps waiting until the time is up")
    func waitsForThePhone() {
        #expect(SmsDelivery.state(now: "sending", waited: 2, confirmed: false) == "sending")
        #expect(SmsDelivery.state(now: "sending", waited: SmsDelivery.timeout - 1, confirmed: false) == "sending")
    }

    @Test("A text the phone never echoes is called failed")
    func failsAfterTheTimeout() {
        #expect(SmsDelivery.state(now: "sending", waited: SmsDelivery.timeout, confirmed: false) == "failed")
        #expect(SmsDelivery.state(now: "sending", waited: SmsDelivery.timeout + 60, confirmed: false) == "failed")
    }

    @Test("The phone's echo settles the text")
    func theEchoSettlesTheText() {
        #expect(SmsDelivery.state(now: "sending", waited: 1, confirmed: true) == "sent")
    }

    @Test("A settled text stays settled")
    func settledStaysSettled() {
        #expect(SmsDelivery.state(now: "sent", waited: 600, confirmed: false) == "sent")
        #expect(SmsDelivery.state(now: "failed", waited: 0, confirmed: true) == "failed")
    }

    @Test("Only a text that is on its way is waiting")
    func whatIsWaiting() {
        #expect(SmsDelivery.isWaiting("sending"))
        #expect(SmsDelivery.isWaiting("sent") == false)
        #expect(SmsDelivery.isWaiting("failed") == false)
    }
}

@Suite("Sending packets")
struct SendOutcomeTests {
    @Test("A packet that went out says so")
    func sentPacket() {
        #expect(SendOutcome.sent.isSent)
        #expect(SendOutcome.sent.reason == nil)
    }

    @Test("A packet that was dropped says why")
    func droppedPacket() {
        #expect(SendOutcome.noPhone.isSent == false)
        #expect(SendOutcome.linkNotReady.isSent == false)
        #expect(SendOutcome.noPhone.reason?.isEmpty == false)
        #expect(SendOutcome.linkNotReady.reason?.isEmpty == false)
    }
}
