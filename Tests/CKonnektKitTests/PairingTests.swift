import Foundation
import Testing

@testable import CKonnektKit

@Suite("Pairing")
struct PairingTests {
    /// A request asks the phone to pair and carries a timestamp.
    @Test("A request asks the phone to pair and carries a timestamp")
    func request() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let packet = Pairing.request(now: now)
        #expect(packet.type == "kdeconnect.pair")
        #expect(packet.bool("pair") == true)
        #expect(packet.int("timestamp") == 1_700_000_000)
    }

    /// A rejection says no.
    @Test("A rejection says no")
    func rejection() {
        let packet = Pairing.reject()
        #expect(packet.bool("pair") == false)
    }

    /// The phone tells a request and an answer apart by the timestamp.
    ///
    /// The desktop client sends a timestamp with a request and leaves it out
    /// of an answer. The phone does the same, so the two agree.
    @Test("An answer carries no timestamp")
    func answerHasNoTimestamp() {
        let packet = Pairing.accept()
        #expect(packet.bool("pair") == true)
        #expect(packet.int("timestamp") == nil)
    }

    /// The phone accepts the request we sent.
    @Test("The phone accepts a request")
    func acceptsOurRequest() {
        var pairing = Pairing()
        _ = pairing.startRequesting()
        #expect(pairing.state == .requested)

        // The phone answers with the same message, without a timestamp.
        let answer = Pairing.accept()
        #expect(pairing.receive(answer) == .accepted)
        #expect(pairing.state == .paired)
    }

    /// The phone turns the request down.
    @Test("The phone turns a request down")
    func rejectsOurRequest() {
        var pairing = Pairing()
        _ = pairing.startRequesting()

        #expect(pairing.receive(Pairing.reject()) == .rejected)
        #expect(pairing.state == .notPaired)
    }

    /// The phone asks to pair with us.
    @Test("The phone asks to pair")
    func phoneAsksToPair() {
        var pairing = Pairing()
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        #expect(pairing.receive(Pairing.request(now: now), now: now) == .needsApproval(replacesExistingTrust: false))
        #expect(pairing.state == .requestedByPeer)
    }

    /// A request from a device whose clock is off is refused.
    @Test("A request with a clock that is off is refused")
    func refusesARequestWithADifferentClock() {
        var pairing = Pairing()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let other = Date(timeIntervalSince1970: 1_700_000_000 - 120)

        #expect(pairing.receive(Pairing.request(now: other), now: now) == .clockMismatch)
        #expect(pairing.state == .notPaired)
    }

    /// A request without a timestamp is refused.
    @Test("A request without a timestamp is refused")
    func refusesARequestWithoutATimestamp() {
        var pairing = Pairing()
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // An answer is the same message without a timestamp. It does not
        // count as a request.
        #expect(pairing.receive(Pairing.accept(), now: now) == .clockMismatch)
        #expect(pairing.state == .notPaired)
    }

    /// The user says yes to a request the phone sent.
    @Test("The user accepts a request from the phone")
    func userAccepts() {
        var pairing = Pairing()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        _ = pairing.receive(Pairing.request(now: now), now: now)

        let answer = pairing.approve()
        #expect(answer.bool("pair") == true)
        #expect(pairing.state == .paired)
    }

    /// The user says no to a request the phone sent.
    @Test("The user turns a request down")
    func userCancels() {
        var pairing = Pairing()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        _ = pairing.receive(Pairing.request(now: now), now: now)

        let answer = pairing.cancel()
        #expect(answer.bool("pair") == false)
        #expect(pairing.state == .notPaired)
    }

    /// A second request while the first one is open is ignored.
    @Test("A second request is ignored")
    func ignoresASecondRequest() {
        var pairing = Pairing()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        _ = pairing.receive(Pairing.request(now: now), now: now)

        #expect(pairing.receive(Pairing.request(now: now), now: now) == .ignore)
        #expect(pairing.state == .requestedByPeer)
    }

    /// The phone unpairs us.
    @Test("The phone unpairs us")
    func handlesAnUnpair() {
        var pairing = Pairing()
        _ = pairing.startRequesting()
        _ = pairing.receive(Pairing.accept())
        pairing.markTrusted()
        #expect(pairing.state == .paired)

        #expect(pairing.receive(Pairing.reject()) == .unpaired)
        #expect(pairing.state == .notPaired)
    }

    /// A trusted phone can take back its trust after the Mac restarts.
    ///
    /// The pinned certificate is the persisted trust. The in-memory pairing
    /// negotiation starts empty after a restart, but an unpair packet still
    /// has to be recognized.
    @Test("A restored trusted phone can unpair the Mac")
    func restoredTrustHandlesUnpair() {
        var pairing = Pairing(isTrusted: true)
        #expect(pairing.state == .paired)
        #expect(pairing.isTrusted)

        #expect(pairing.receive(Pairing.reject()) == .unpaired)
        #expect(pairing.state == .notPaired)
        #expect(pairing.isTrusted == false)
    }

    /// A trusted phone that asks to pair again ends the old trust at once.
    @Test("A trusted phone asks to pair again")
    func trustedPhoneStartsANewPairing() {
        var pairing = Pairing(isTrusted: true)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        #expect(
            pairing.receive(Pairing.request(now: now), now: now)
                == .needsApproval(replacesExistingTrust: true)
        )
        #expect(pairing.state == .requestedByPeer)
        #expect(pairing.isTrusted == false)
    }

    /// A request that is never answered gives up.
    @Test("A request that is never answered gives up")
    func timesOut() {
        var pairing = Pairing()
        _ = pairing.startRequesting()
        pairing.timeOut()
        #expect(pairing.state == .notPaired)
    }
}
