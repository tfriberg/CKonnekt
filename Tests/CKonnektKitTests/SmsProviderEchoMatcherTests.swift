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
        unattributed: Bool = false
    ) -> SmsProviderAttempt {
        SmsProviderAttempt(
            id: id,
            body: body,
            address: address,
            deliveryState: state,
            providerId: providerId,
            retiredProviderIds: retiredProviderIds,
            hasUnattributedProviderAttempt: unattributed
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

    @Test("Two identical attempts are ambiguous")
    func ambiguousAttempts() {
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
}
