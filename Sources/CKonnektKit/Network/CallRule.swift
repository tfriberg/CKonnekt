import Foundation

/// Works out whether the Mac calls a phone it has heard from.
///
/// The rule is the one the reference clients follow: a phone that is heard
/// is called when the Mac has no connection to it. The call is rate limited,
/// because a phone on the network announces itself every few seconds, and
/// a phone that does not answer must not be called over and over.
enum CallRule {
    /// What the Mac knows about a phone.
    struct Peer: Sendable, Equatable {
        /// The address the Mac knows.
        var host: String
        /// The port the Mac knows.
        var port: UInt16
        /// True when the phone is at another address than before.
        var addressChanged: Bool
        /// True when the user has paired this phone.
        var isPaired: Bool
        /// True when there is a connection the Mac talks over.
        var hasLink: Bool
        /// True when a connection is on its way.
        var hasPendingLink: Bool
        /// The address of the connection the Mac talks over.
        var linkHost: String?
        /// When the Mac last called this phone.
        var lastCallAt: Date?
    }

    /// What the Mac does with a phone it has heard from.
    enum Decision: Sendable, Equatable {
        /// Nothing to do.
        case wait
        /// Call the phone at the address the Mac knows.
        case call
        /// The connection in use is at another address. It is closed, and
        /// the phone is called at the address it was heard at.
        case replace
    }

    /// How long the Mac waits before it calls a phone it has heard from
    /// again.
    public static let callInterval: TimeInterval = 15

    /// What the Mac does with a phone it has heard from.
    static func decision(peer: Peer, now: Date = Date()) -> Decision {
        guard peer.host.isEmpty == false else { return .wait }

        // A call that is on its way is not followed by another one. The link
        // that comes out of it says which of the two connections is the one
        // the phone talks over.
        guard peer.hasPendingLink == false else { return .wait }

        // A connection in use is the one the phone talks over. It is only
        // given up when the phone is heard at another address: the phone
        // moved, and the old connection reaches an address that is not the
        // phone any more.
        if peer.hasLink {
            guard PlainAddress.isSamePlace(peer.linkHost, peer.host) == false else {
                return .wait
            }
            return .replace
        }

        // A phone at another address is called at once. The address it was
        // heard at is the one the Mac calls it on, and a phone that moved
        // must not wait for the next announcement.
        if peer.addressChanged { return .call }

        // A phone that is not paired is only called when it turns up at a
        // new address. The user has to accept it before it is worth more.
        guard peer.isPaired else { return .wait }

        guard let last = peer.lastCallAt else { return .call }
        return now.timeIntervalSince(last) >= callInterval ? .call : .wait
    }
}
