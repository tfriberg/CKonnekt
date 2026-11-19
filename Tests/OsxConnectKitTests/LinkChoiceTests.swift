import Foundation
import Testing

@testable import OsxConnectKit

@Suite("Link choice")
struct LinkChoiceTests {
    /// The phone keeps the connection whose identity arrived last, and the
    /// identity goes out right after the handshake. Both sides have to make
    /// the same choice, or each side closes the connection the other one is
    /// using, and the link never settles.
    @Test("The connection whose handshake finished last is kept")
    func keepsTheNewerConnection() {
        #expect(LinkChoice.replaces(current: 100, newcomer: 200))
        #expect(LinkChoice.replaces(current: 200, newcomer: 100) == false)
    }

    @Test("A connection without a finished handshake gives way")
    func anUnfinishedHandshakeGivesWay() {
        #expect(LinkChoice.replaces(current: nil, newcomer: 100))
        #expect(LinkChoice.replaces(current: 100, newcomer: nil))
        #expect(LinkChoice.replaces(current: nil, newcomer: nil))
    }

    /// Two connections that finished at the same moment are the same age.
    /// The one in use stays, because replacing it would start the churn
    /// again.
    @Test("A connection of the same age stays in use")
    func theSameAgeStays() {
        #expect(LinkChoice.replaces(current: 100, newcomer: 100) == false)
    }
}
