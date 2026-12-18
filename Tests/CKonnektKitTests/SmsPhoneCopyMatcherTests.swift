import Foundation
import Testing
@testable import CKonnektKit

@Suite("The phone's own copy of a text the Mac sent")
struct SmsPhoneCopyMatcherTests {
    private func candidate(
        id: UUID = UUID(),
        body: String = "On my way",
        address: String = "+1 202 555 0100",
        state: String = SmsDelivery.sending.rawValue,
        providerId: String = "",
        retiredProviderIds: [String] = [],
        sentAt: Date? = Date(timeIntervalSince1970: 1_000)
    ) -> SmsPhoneCopyCandidate {
        SmsPhoneCopyCandidate(
            id: id,
            body: body,
            address: address,
            deliveryState: state,
            providerId: providerId,
            retiredProviderIds: retiredProviderIds,
            wentOnTheWireAt: sentAt
        )
    }

    @Test("A copy that comes back after the send joins the bubble")
    func copyAfterTheSend() {
        let id = UUID()
        let candidate = candidate(id: id)

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_001),
                candidates: [candidate]
            ) == .current(id)
        )
    }

    @Test("A copy that comes back much later is something else")
    func copyTooLate() {
        // A reply with the same words is not the text the Mac sent. The
        // phone's copy comes back while the phone is still answering for it.
        let candidate = candidate()

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_000 + SmsPhoneCopyMatcher.window + 10),
                candidates: [candidate]
            ) == .none
        )
    }

    @Test("A copy for another number is not this text")
    func copyForAnotherNumber() {
        let candidate = candidate()

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0199",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_001),
                candidates: [candidate]
            ) == .none
        )
    }

    @Test("A copy without a number is matched by its words")
    func copyWithoutANumber() {
        let id = UUID()
        let candidate = candidate(id: id)

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_001),
                candidates: [candidate]
            ) == .current(id)
        )
    }

    @Test("Two identical texts cannot be told apart")
    func identicalTexts() {
        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_001),
                candidates: [candidate(), candidate()]
            ) == .ambiguous
        )
    }

    @Test("A text that never left the Mac has no copy on the phone")
    func queuedText() {
        let candidate = candidate(state: SmsDelivery.queued.rawValue)

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_001),
                candidates: [candidate]
            ) == .none
        )
    }

    @Test("A text that was never on the wire has no copy on the phone")
    func textWithoutAWireTime() {
        let candidate = candidate(sentAt: nil)

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 1_001),
                candidates: [candidate]
            ) == .none
        )
    }

    @Test("A row the bubble already knows is that bubble's copy")
    func knownRow() {
        // The bubble already stands for this row, so the row is never a
        // message of its own, however late it comes back.
        let id = UUID()
        let candidate = candidate(id: id, providerId: "50")

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 9_999),
                candidates: [candidate]
            ) == .current(id)
        )
    }

    @Test("A row the bubble retired is that bubble's copy")
    func retiredRow() {
        let id = UUID()
        let candidate = candidate(id: id, retiredProviderIds: ["50"])

        #expect(
            SmsPhoneCopyMatcher.match(
                copyBody: "On my way",
                copyAddress: "+1 202 555 0100",
                providerId: "50",
                arrivedAt: Date(timeIntervalSince1970: 9_999),
                candidates: [candidate]
            ) == .current(id)
        )
    }

    @Test("A text the phone reported sent keeps that state")
    func sentTextKeepsItsState() {
        // The phone's own copy does not change what the phone already said.
        #expect(SmsDelivery.mayCarryAPhoneCopy(SmsDelivery.sent.rawValue))
        #expect(SmsDelivery.mayCarryAPhoneCopy(SmsDelivery.unconfirmed.rawValue))
        #expect(SmsDelivery.mayCarryAPhoneCopy(SmsDelivery.phoneHasIt.rawValue))
        #expect(SmsDelivery.mayCarryAPhoneCopy(SmsDelivery.queued.rawValue) == false)
        #expect(SmsDelivery.mayCarryAPhoneCopy(SmsDelivery.failed.rawValue) == false)
        #expect(SmsDelivery.mayCarryAPhoneCopy(SmsDelivery.draft.rawValue) == false)
    }
}
