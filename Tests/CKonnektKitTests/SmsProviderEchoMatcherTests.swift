import Foundation
import Testing
@testable import CKonnektKit

@Suite("SMS provider echo matching")
struct SmsProviderEchoMatcherTests {
    private func attempt(
        id: UUID = UUID(),
        body: String = "On my way",
        address: String = "+1 202 555 0100",
        state: String = SmsDelivery.sending.rawValue,
        providerId: String = "",
        retiredProviderIds: [String] = [],
        unattributed: Bool = false,
        attemptedAt: Date = Date(timeIntervalSince1970: 1_000)
    ) -> SmsProviderAttempt {
        SmsProviderAttempt(
            id: id,
            body: body,
            address: address,
            deliveryState: state,
            providerId: providerId,
            retiredProviderIds: retiredProviderIds,
            hasUnattributedProviderAttempt: unattributed,
            attemptedAt: attemptedAt
        )
    }

    @Test("An exact provider id owns the echo")
    func exactProviderID() {
        let id = UUID()
        let candidate = attempt(id: id, providerId: "50")

        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "50",
                attempts: [candidate]
            ) == .current(id)
        )
    }

    @Test("A provider id cannot update another recipient")
    func providerIDNeedsTheSameRecipient() {
        let candidate = attempt(providerId: "50")

        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0199",
                providerId: "50",
                attempts: [candidate]
            ) == .none
        )
    }

    @Test("An old provider id is retired")
    func retiredProviderID() {
        let candidate = attempt(retiredProviderIds: ["49"])

        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "49",
                attempts: [candidate]
            ) == .retired
        )
    }

    @Test("A retired id for another recipient is not retired here")
    func retiredProviderIDNeedsTheSameRecipient() {
        let candidate = attempt(retiredProviderIds: ["49"])

        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0199",
                providerId: "49",
                attempts: [candidate]
            ) == .none
        )
    }

    @Test("A retry without an attempt id stays unattributed")
    func unattributedRetry() {
        let id = UUID()
        let candidate = attempt(
            id: id,
            state: SmsDelivery.unconfirmed.rawValue,
            unattributed: true
        )

        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "50",
                attempts: [candidate]
            ) == .unattributed(id)
        )
        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "51",
                attempts: [candidate]
            ) == .unattributed(id)
        )
    }

    @Test("Two identical texts belong to the newest attempt")
    func identicalTextsGoToTheNewestAttempt() {
        // The phone sends its rows newest first, so the newest row is the
        // newest attempt's. The older bubble keeps waiting for its own row.
        let older = UUID()
        let newer = UUID()
        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "50",
                attempts: [
                    attempt(id: older, attemptedAt: Date(timeIntervalSince1970: 1_000)),
                    attempt(id: newer, attemptedAt: Date(timeIntervalSince1970: 2_000))
                ]
            ) == .current(newer)
        )
    }

    @Test("Two identical texts sent at the same moment are ambiguous")
    func identicalTextsAtTheSameMoment() {
        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "50",
                attempts: [attempt(), attempt()]
            ) == .ambiguous
        )
    }

    @Test("A settled attempt does not take a later echo")
    func settledAttempt() {
        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "50",
                attempts: [attempt(state: SmsDelivery.sent.rawValue)]
            ) == .none
        )
    }

    @Test("A text that is still queued cannot be confirmed by the phone")
    func queuedAttempt() {
        // The text never left the Mac, so the phone cannot have it yet. A
        // row with the same words belongs to something else.
        #expect(
            SmsProviderEchoMatcher.match(
                echoBody: "On my way",
                echoAddress: "+1 202 555 0100",
                providerId: "50",
                attempts: [attempt(state: SmsDelivery.queued.rawValue)]
            ) == .none
        )
    }
}
