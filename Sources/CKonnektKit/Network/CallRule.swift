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
        /// The address of the connection the Mac talks over.
        var linkHost: String?
        /// True when a connection is on its way.
        var hasPendingLink: Bool
        /// The address of the connection that is on its way.
        var pendingHost: String?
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
        case replaceLink
        /// The connection on its way is at another address. It is closed,
        /// and the phone is called at the address it was heard at.
        case replacePending
        /// Both connections are at another address. They are closed, and
        /// the phone is called at the address it was heard at.
        case replaceBoth
    }

    /// How long the Mac waits before it calls a phone it has heard from
    /// again.
    public static let callInterval: TimeInterval = 15

    /// What the Mac does with a phone it has heard from.
    static func decision(peer: Peer, now: Date = Date()) -> Decision {
        guard peer.host.isEmpty == false else { return .wait }

        // A connection that reaches an address the phone has left is of no
        // use. The phone moved, and the old connection reaches an address
        // that is not the phone any more.
        let linkIsElsewhere = peer.hasLink
            && PlainAddress.isSamePlace(peer.linkHost, peer.host) == false
        let pendingIsElsewhere = peer.hasPendingLink
            && PlainAddress.isSamePlace(peer.pendingHost, peer.host) == false
        switch (linkIsElsewhere, pendingIsElsewhere) {
        case (true, true): return .replaceBoth
        case (true, false): return .replaceLink
        case (false, true): return .replacePending
        case (false, false): break
        }

        // A connection that is on its way and is at the right address is
        // left alone. It says which of the two connections is the one the
        // phone talks over.
        guard peer.hasPendingLink == false else { return .wait }

        // A phone that is already connected is called again all the same,
        // when it is heard at the address the link is on.
        //
        // The reference clients call a device they hear from whether or not
        // a connection is in use: kdeconnect-kde's deviceDiscovered has no
        // check for an existing link, and the connection whose handshake
        // finished last is the one both sides keep. That is what heals a
        // link whose phone wedged. A wedged phone keeps its TCP connection
        // alive — its kernel answers the keepalive probes even though its
        // app is gone — so a dead link looks healthy and nothing but a
        // fresh handshake replaces it. Measured live on 2026-12-19: the Mac
        // held a link to a phone that had come back, heard it announce
        // itself every few seconds, and never called it again, because the
        // link looked alive and the rule said to leave a connected phone
        // alone. The rate limit below keeps the cadence; the phone
        // broadcasts far more often than it is called.
        //
        // A sighting at another address of the same phone is different: a
        // phone that answers on two families is one phone, and the
        // connection that works is not given up for the other one.
        if peer.hasLink,
           PlainAddress.isSameAddress(peer.linkHost, peer.host) == false {
            return .wait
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
