import Foundation
import Testing

@testable import CKonnektKit

@Suite("Calling a phone")
struct CallRuleTests {
    private func peer(
        host: String = "192.0.2.102",
        addressChanged: Bool = false,
        isPaired: Bool = true,
        hasLink: Bool = false,
        linkHost: String? = nil,
        hasPendingLink: Bool = false,
        pendingHost: String? = nil,
        lastCallAt: Date? = nil
    ) -> CallRule.Peer {
        CallRule.Peer(
            host: host,
            port: 1716,
            addressChanged: addressChanged,
            isPaired: isPaired,
            hasLink: hasLink,
            linkHost: linkHost,
            hasPendingLink: hasPendingLink,
            pendingHost: pendingHost,
            lastCallAt: lastCallAt
        )
    }

    /// A phone that is heard from and is not connected is called.
    ///
    /// The reference clients call a device they hear from, and that is how a
    /// phone that comes back is reached.
    @Test("A phone that is heard from is called")
    func callsAPhoneThatIsHeardFrom() {
        #expect(CallRule.decision(peer: peer()) == .call)
    }

    /// A phone that is connected is called again when it is heard from
    /// later.
    ///
    /// The reference clients call a device they hear from whether or not a
    /// connection is in use, and the connection whose handshake finished
    /// last is the one both sides keep. That is what heals a link whose
    /// phone wedged: the phone's kernel answers the keepalive probes even
    /// though its app is gone, so the link looks alive and only a fresh
    /// handshake replaces it.
    @Test("A phone that is connected is called again when it is heard from later")
    func callsAConnectedPhoneHeardFromLater() {
        let now = Date()
        let longAgo = now.addingTimeInterval(-CallRule.callInterval - 1)
        #expect(
            CallRule.decision(
                peer: peer(hasLink: true, linkHost: "192.0.2.102", lastCallAt: longAgo),
                now: now
            ) == .call
        )
    }

    /// The rate limit holds for a connected phone too. The phone announces
    /// itself every few seconds, and each announcement must not open a new
    /// connection.
    @Test("A connected phone is not called again right away")
    func doesNotCallAConnectedPhoneTooOften() {
        let now = Date()
        let justCalled = now.addingTimeInterval(-2)
        #expect(
            CallRule.decision(
                peer: peer(hasLink: true, linkHost: "192.0.2.102", lastCallAt: justCalled),
                now: now
            ) == .wait
        )
    }

    /// A call that is on its way is not followed by another one.
    ///
    /// The link that comes out of it says which of the two connections is
    /// the one the phone talks over.
    @Test("A phone that is being called is not called again")
    func doesNotCallTwiceAtOnce() {
        #expect(
            CallRule.decision(
                peer: peer(hasPendingLink: true, pendingHost: "192.0.2.102")
            ) == .wait
        )
    }

    /// A phone without an address cannot be called.
    @Test("A phone without an address is not called")
    func doesNotCallWithoutAnAddress() {
        #expect(CallRule.decision(peer: peer(host: "")) == .wait)
    }

    /// A phone at another address is called at once.
    ///
    /// The address it was heard at is the one the Mac calls it on, and a
    /// phone that moved must not wait for the next announcement.
    @Test("A phone at another address is called at once")
    func callsAPhoneThatMoved() {
        let now = Date()
        #expect(
            CallRule.decision(
                peer: peer(addressChanged: true, lastCallAt: now),
                now: now
            ) == .call
        )
    }

    /// A phone that is not paired is only called when it turns up at a new
    /// address. The user has to accept it before it is worth more.
    @Test("A phone that is not paired is not called again")
    func doesNotCallAnUnknownPhoneAgain() {
        #expect(CallRule.decision(peer: peer(isPaired: false)) == .wait)
        #expect(
            CallRule.decision(peer: peer(addressChanged: true, isPaired: false)) == .call
        )
    }

    /// A phone announces itself every few seconds. The Mac must not call it
    /// every time it says something.
    @Test("A phone that announces itself is not called over and over")
    func doesNotCallTooOften() {
        let now = Date()
        let justCalled = now.addingTimeInterval(-2)
        #expect(
            CallRule.decision(peer: peer(lastCallAt: justCalled), now: now) == .wait
        )
        let longAgo = now.addingTimeInterval(-CallRule.callInterval - 1)
        #expect(
            CallRule.decision(peer: peer(lastCallAt: longAgo), now: now) == .call
        )
    }

    /// A phone that moved while the old connection was open must get a new
    /// connection. The old one reaches an address that is not the phone any
    /// more, so it is given up.
    @Test("A connection at an old address is given up")
    func replacesAConnectionAtAnOldAddress() {
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasLink: true,
                    linkHost: "192.0.2.210"
                )
            ) == .replaceLink
        )
    }

    /// A call that is on its way to an old address is of no use. The phone
    /// has moved on, and the call must not keep the Mac from calling it at
    /// the address it was heard at.
    @Test("A call on its way to an old address is given up")
    func replacesACallToAnOldAddress() {
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasPendingLink: true,
                    pendingHost: "192.0.2.210"
                )
            ) == .replacePending
        )
    }

    /// Both connections can be at the old address.
    @Test("Both connections at an old address are given up")
    func replacesBothConnectionsAtAnOldAddress() {
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasLink: true,
                    linkHost: "192.0.2.210",
                    hasPendingLink: true,
                    pendingHost: "192.0.2.210"
                )
            ) == .replaceBoth
        )
    }

    /// The address in the socket carries a prefix, and the phone may have
    /// an IPv6 address on another interface. Neither is the phone moving.
    ///
    /// A sighting in the mapped form is at the very address the link is
    /// on, so it is the one that heals a wedged link: rate limited like
    /// any other call. A sighting on the phone's other interface is not
    /// the address the link is on, so the working connection is kept.
    @Test("The same address written in two ways is not a move")
    func doesNotReplaceTheSameAddress() {
        let now = Date()
        let justCalled = now.addingTimeInterval(-2)
        let longAgo = now.addingTimeInterval(-CallRule.callInterval - 1)
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasLink: true,
                    linkHost: "::ffff:192.0.2.137",
                    lastCallAt: justCalled
                ),
                now: now
            ) == .wait
        )
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasLink: true,
                    linkHost: "::ffff:192.0.2.137",
                    lastCallAt: longAgo
                ),
                now: now
            ) == .call
        )
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasLink: true,
                    linkHost: "fe80::1%en0"
                )
            ) == .wait
        )
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "192.0.2.137",
                    hasPendingLink: true,
                    pendingHost: "::ffff:192.0.2.137"
                )
            ) == .wait
        )
    }

    /// A connection whose address is not known is not given up on a guess.
    @Test("A connection without an address is not given up")
    func doesNotReplaceAnUnknownAddress() {
        #expect(
            CallRule.decision(
                peer: peer(hasLink: true, linkHost: nil)
            ) == .wait
        )
        #expect(
            CallRule.decision(
                peer: peer(hasPendingLink: true, pendingHost: nil)
            ) == .wait
        )
    }

    /// A phone that answers on an IPv4 address and on an IPv6 address is one
    /// phone. The connection that works is not given up for the other one.
    @Test("A phone on two families is not given up")
    func doesNotReplaceTheOtherFamily() {
        #expect(
            CallRule.decision(
                peer: peer(
                    host: "2001:db8::1",
                    hasLink: true,
                    linkHost: "192.0.2.102"
                )
            ) == .wait
        )
    }
}
