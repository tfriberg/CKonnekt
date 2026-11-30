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

    /// The Mac is quiet while every phone it knows is connected.
    ///
    /// An announcement makes the phone open a second connection, and the
    /// second connection replaces the first one.
    @Test("The Mac is quiet while every phone is connected")
    func quietWhileEveryPhoneIsConnected() {
        #expect(
            AnnounceRule.shouldAnnounce(peers: [peer(hasLink: true)]) == false
        )
        #expect(
            AnnounceRule.shouldAnnounce(
                peers: [peer(hasLink: true), peer(hasLink: true)]
            ) == false
        )
    }

    /// The Mac speaks up while one of its phones is away.
    ///
    /// A phone that comes back has to find the Mac, even when another phone
    /// is connected and kept the Mac quiet before.
    @Test("The Mac speaks up while one phone is away")
    func speaksUpWhileAPhoneIsAway() {
        #expect(
            AnnounceRule.shouldAnnounce(
                peers: [peer(hasLink: true), peer(hasLink: false)]
            ) == true
        )
    }
}
