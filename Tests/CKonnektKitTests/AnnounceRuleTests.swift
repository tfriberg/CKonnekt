import Foundation
import Testing

@testable import CKonnektKit

@Suite("Announcing the Mac")
struct AnnounceRuleTests {
    private func peer(isPaired: Bool = true, hasLink: Bool = false) -> AnnounceRule.Peer {
        AnnounceRule.Peer(isPaired: isPaired, hasLink: hasLink)
    }

    /// The Mac announces itself while it knows no paired phone.
    ///
    /// A phone that has not been paired yet has to find the Mac.
    @Test("The Mac announces itself when it knows no paired phone")
    func announcesWithoutAPairedPhone() {
        #expect(AnnounceRule.shouldAnnounce(peers: []) == true)
        #expect(
            AnnounceRule.shouldAnnounce(peers: [peer(isPaired: false)]) == true
        )
    }

    /// The Mac is quiet while a phone it knows is connected.
    ///
    /// An announcement makes the phone open a second connection, and the
    /// second connection replaces the first one. That happened every thirty
    /// seconds and took the CPU away from the rest of the Mac.
    @Test("The Mac is quiet while a phone is connected")
    func quietWhileAPhoneIsConnected() {
        #expect(
            AnnounceRule.shouldAnnounce(peers: [peer(hasLink: true)]) == false
        )
        #expect(
            AnnounceRule.shouldAnnounce(
                peers: [peer(hasLink: true), peer(hasLink: true)]
            ) == false
        )
    }

    /// One phone being connected does not make the Mac loud again for the
    /// other one. The phone that is away announces itself, and the Mac calls
    /// it at the address it was heard at.
    @Test("One connected phone keeps the Mac quiet")
    func quietWhileOnePhoneIsConnectedAndAnotherIsAway() {
        #expect(
            AnnounceRule.shouldAnnounce(
                peers: [peer(hasLink: true), peer(hasLink: false)]
            ) == false
        )
    }

    /// The Mac announces itself when every phone it knows is away.
    @Test("The Mac announces itself when every phone is away")
    func announcesWhileEveryPhoneIsAway() {
        #expect(
            AnnounceRule.shouldAnnounce(
                peers: [peer(hasLink: false), peer(hasLink: false)]
            ) == true
        )
    }
}
