import Foundation
import Testing
@testable import CKonnektKit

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
        let draft = messagePacket(["body": .string("Not sent yet"), "type": .number(3)])
        let outbox = messagePacket(["body": .string("On the way"), "type": .number(4)])
        let queued = messagePacket(["body": .string("Queued"), "type": .number(6)])
        let failed = messagePacket(["body": .string("No signal"), "type": .number(5)])
        let inbox = messagePacket(["body": .string("No"), "type": .number(1)])
        #expect(SmsMessage.parse(sent).first?.deliveryState == "sent")
        #expect(SmsMessage.parse(draft).first?.deliveryState == "draft")
        #expect(SmsMessage.parse(outbox).first?.deliveryState == "androidSending")
        #expect(SmsMessage.parse(queued).first?.deliveryState == "androidSending")
        #expect(SmsMessage.parse(failed).first?.deliveryState == "androidFailed")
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
        #expect(SmsRequests.threadIdValue("thread-alex") == .string("thread-alex"))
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
        #expect(SmsDelivery.state(now: "sending", waited: 2) == "sending")
        #expect(SmsDelivery.state(now: "sending", waited: SmsDelivery.timeout - 1) == "sending")
    }

    @Test("A missing Android confirmation is unconfirmed, not failed")
    func becomesUnconfirmedAfterTheTimeout() {
        #expect(SmsDelivery.state(now: "sending", waited: SmsDelivery.timeout) == "unconfirmed")
        #expect(SmsDelivery.state(now: "sending", waited: SmsDelivery.timeout + 60) == "unconfirmed")
    }

    @Test("Android's in-progress status never becomes an unavailable status")
    func androidProgressStaysInProgress() {
        #expect(SmsDelivery.state(now: "androidSending", waited: 0) == "androidSending")
        #expect(SmsDelivery.state(
            now: "androidSending",
            waited: SmsDelivery.timeout + 60
        ) == "androidSending")
    }

    @Test("A queued text keeps waiting, even after a restart")
    func queuedTextKeepsWaiting() {
        #expect(SmsDelivery.state(now: "queued", waited: 0) == "queued")
        #expect(SmsDelivery.state(now: "queued", waited: 60 * 60) == "queued")
        #expect(SmsDelivery.isQueued("queued"))
        #expect(SmsDelivery.isQueued("sending") == false)
    }

    @Test("A settled text stays settled")
    func settledStaysSettled() {
        #expect(SmsDelivery.state(now: "sent", waited: 600) == "sent")
        #expect(SmsDelivery.state(now: "failed", waited: 0) == "failed")
        #expect(SmsDelivery.state(now: "androidFailed", waited: 0) == "androidFailed")
        #expect(SmsDelivery.state(now: "unconfirmed", waited: 0) == "unconfirmed")
        #expect(SmsDelivery.state(now: "draft", waited: 0) == "draft")
    }

    @Test("Only a text that is on its way is waiting")
    func whatIsWaiting() {
        #expect(SmsDelivery.isWaiting("sending"))
        #expect(SmsDelivery.isWaiting("queued") == false)
        #expect(SmsDelivery.isWaiting("sent") == false)
        #expect(SmsDelivery.isWaiting("failed") == false)
    }

    @Test("Only a text that is on its way is asked for again")
    func whatIsStillOnItsWay() {
        #expect(SmsDelivery.isOnItsWay("sending"))
        #expect(SmsDelivery.isOnItsWay("androidSending"))
        // A text that waits for the phone has not gone out yet. There is
        // nothing to ask about until it has.
        #expect(SmsDelivery.isOnItsWay("queued") == false)
        // The phone has had its chance and has said everything it will say.
        #expect(SmsDelivery.isOnItsWay("unconfirmed") == false)
        #expect(SmsDelivery.isOnItsWay("sent") == false)
        #expect(SmsDelivery.isOnItsWay("failed") == false)
        #expect(SmsDelivery.isOnItsWay("androidFailed") == false)
        #expect(SmsDelivery.isOnItsWay("draft") == false)
    }

    @Test("Failed and unconfirmed texts can be retried, but a sent text cannot")
    func whatCanBeRetried() {
        #expect(SmsDelivery.isRetryable("failed"))
        #expect(SmsDelivery.isRetryable("androidFailed"))
        #expect(SmsDelivery.isRetryable("androidSending"))
        #expect(SmsDelivery.isRetryable("unconfirmed"))
        #expect(SmsDelivery.isRetryable("queued") == false)
        #expect(SmsDelivery.isRetryable("sending") == false)
        #expect(SmsDelivery.isRetryable("sent") == false)
        #expect(SmsDelivery.isRetryable("draft") == false)
    }

    @Test("A received message never shows an outgoing delivery status")
    func receivedMessageHasNoDeliveryStatus() {
        #expect(SmsDelivery.status(for: "sent", isOutgoing: false) == nil)
        #expect(SmsDelivery.status(for: "", isOutgoing: false) == nil)
        #expect(SmsDelivery.status(for: "sent", isOutgoing: true) == .sent)
        #expect(SmsDelivery.status(for: "sending", isOutgoing: true) == .sending)
    }

    @Test("Only a text that was on the wire can be confirmed by the phone")
    func whatCanStillBeConfirmed() {
        #expect(SmsDelivery.mayStillBeConfirmed("sending"))
        #expect(SmsDelivery.mayStillBeConfirmed("androidSending"))
        #expect(SmsDelivery.mayStillBeConfirmed("unconfirmed"))
        #expect(SmsDelivery.mayStillBeConfirmed("failed"))
        #expect(SmsDelivery.mayStillBeConfirmed("androidFailed"))
        // A text that waits for the phone never left the Mac. The phone
        // cannot have it yet, so its rows say nothing about it.
        #expect(SmsDelivery.mayStillBeConfirmed("queued") == false)
        #expect(SmsDelivery.mayStillBeConfirmed("sent") == false)
        #expect(SmsDelivery.mayStillBeConfirmed("draft") == false)
    }

    @Test("An unavailable Android status can be sent again without claiming failure")
    func unavailableStatusOffersSendAgain() {
        #expect(SmsDelivery.resendTitle(for: "unconfirmed") == "Send again")
        #expect(SmsDelivery.resendTitle(for: "androidSending") == "Send again")
        #expect(SmsDelivery.resendTitle(for: "failed") == "Try again")
        #expect(SmsDelivery.resendTitle(for: "androidFailed") == "Try again")
    }

    /// The one place the words a bubble shows are written down.
    ///
    /// A conversation is read at a glance, so the vocabulary is a product
    /// decision and it is pinned here once. Every other test in this file
    /// asks about behaviour, not about prose, so a wording change touches
    /// this test and nothing else. What the user was promised is written in
    /// `docs/STORIES.md`.
    @Test("A bubble shows one short status word")
    func shortStatuses() {
        #expect(SmsDelivery.shortStatus(for: "sent") == "sent")
        #expect(SmsDelivery.shortStatus(for: "phoneHasIt") == "sent")
        #expect(SmsDelivery.shortStatus(for: "sending") == "sending")
        #expect(SmsDelivery.shortStatus(for: "androidSending") == "sending")
        #expect(SmsDelivery.shortStatus(for: "unconfirmed") == "unknown")
        #expect(SmsDelivery.shortStatus(for: "queued") == "waiting")
        #expect(SmsDelivery.shortStatus(for: "failed") == "not sent")
        #expect(SmsDelivery.shortStatus(for: "androidFailed") == "not sent")
        #expect(SmsDelivery.shortStatus(for: "draft") == "draft")
        // A state the app does not know is shown as it is, so nothing is
        // hidden from the user.
        #expect(SmsDelivery.shortStatus(for: "somethingNew") == "somethingNew")
    }

    @Test("The short status never claims more than the Mac knows")
    func shortStatusIsTruthful() {
        // The property, not the words: of the whole ladder, only the two
        // states that prove the phone has the text say "sent".
        let saysSent = SmsDelivery.allCases.filter {
            SmsDelivery.shortStatus(for: $0.rawValue) == "sent"
        }
        #expect(Set(saysSent) == [.sent, .phoneHasIt])
        // Every state has a word, so a bubble never shows an empty line.
        for state in SmsDelivery.allCases {
            #expect(SmsDelivery.shortStatus(for: state.rawValue).isEmpty == false)
        }
    }

    @Test("The explanation says what the short status leaves out")
    func explanations() {
        for state in SmsDelivery.allCases {
            #expect(SmsDelivery.explanation(for: state.rawValue).isEmpty == false)
        }
        // The explanation is not the short word: it adds what the user needs
        // to judge whether the text got there.
        for state in SmsDelivery.allCases {
            #expect(SmsDelivery.explanation(for: state.rawValue)
                != SmsDelivery.shortStatus(for: state.rawValue))
        }
        // The error the app stored wins, so the tooltip says what happened.
        #expect(SmsDelivery.explanation(for: "failed", error: "No phone was paired.") == "No phone was paired.")
        // An unknown state has no wording of its own, so the stored error is
        // all there is.
        #expect(SmsDelivery.explanation(for: "somethingNew", error: "Gone.") == "Gone.")
    }

    @Test("The warning before a second send says when a duplicate is possible")
    func resendWarnings() {
        // There are two risks, and the question before a resend says which
        // one applies: a text that may still be on its way can arrive twice,
        // and a text that never left the Mac cannot.
        let cannotArriveTwice = SmsDelivery.resendWarning(for: SmsDelivery.failed.rawValue)
        let mayArriveTwice = SmsDelivery.resendWarning(for: SmsDelivery.unconfirmed.rawValue)
        #expect(cannotArriveTwice != mayArriveTwice)

        // A known failure is one risk, whichever side reported it.
        #expect(SmsDelivery.resendWarning(for: SmsDelivery.androidFailed.rawValue) == cannotArriveTwice)
        // A text the phone is still working on is the other, and so is one
        // the phone has not reported on yet.
        #expect(SmsDelivery.resendWarning(for: SmsDelivery.androidSending.rawValue) == mayArriveTwice)
        #expect(SmsDelivery.resendWarning(for: SmsDelivery.sending.rawValue) == mayArriveTwice)

        // Every state gets a warning, so the question always says what the
        // user is risking.
        for state in SmsDelivery.allCases {
            #expect(SmsDelivery.resendWarning(for: state.rawValue).isEmpty == false)
        }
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
        #expect(SendOutcome.notPaired.isSent == false)
        #expect(SendOutcome.noPhone.reason?.isEmpty == false)
        #expect(SendOutcome.linkNotReady.reason?.isEmpty == false)
        #expect(SendOutcome.notPaired.reason == "The device is not paired with this Mac.")
    }
}
