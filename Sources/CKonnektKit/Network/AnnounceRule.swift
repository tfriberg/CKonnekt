/// Works out whether the Mac may announce itself on the network.
///
/// An announcement is how a phone finds the Mac. It also makes the phone
/// open a second connection, and the second connection replaces the first
/// one, so the Mac stays quiet while a phone is connected.
enum AnnounceRule {
    /// One phone the Mac knows.
    struct Peer: Sendable, Equatable {
        /// True when the user has paired this phone.
        var isPaired: Bool
        /// True when there is a connection the Mac talks over.
        var hasLink: Bool
    }

    /// Whether the Mac announces itself.
    static func shouldAnnounce(peers: [Peer]) -> Bool {
        let paired = peers.filter(\.isPaired)
        // A phone that has not been paired yet has to find the Mac, so the
        // Mac announces itself when it knows no paired phone at all.
        guard paired.isEmpty == false else { return true }
        // The Mac is quiet while a phone it knows is connected. An
        // announcement makes that phone open a second connection, and the
        // second connection replaces the first one.
        return paired.contains(where: \.hasLink) == false
    }
}
