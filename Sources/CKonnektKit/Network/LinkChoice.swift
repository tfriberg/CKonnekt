/// Chooses between two connections to the same phone.
///
/// Both sides open a connection when they find each other, so there can be
/// two connections to one phone for a moment. The phone keeps the one whose
/// identity arrived last, and every side sends its identity right after its
/// handshake is done. The connection whose handshake finished last is
/// therefore the one the phone keeps.
///
/// Keeping the same connection on both sides is what makes the other one
/// harmless. The phone ignores the close of a connection it has already
/// replaced, and so does this app.
enum LinkChoice {
    /// True when the newcomer should take the place of the connection in use.
    ///
    /// - Parameters:
    ///   - current: When the handshake of the connection in use finished.
    ///   - newcomer: When the handshake of the new connection finished.
    /// - Returns: True when the newcomer is the newer connection.
    static func replaces(current: UInt64?, newcomer: UInt64?) -> Bool {
        // A connection without a finished handshake cannot be compared, so
        // the newcomer takes the place.
        guard let current, let newcomer else { return true }
        return newcomer > current
    }
}
