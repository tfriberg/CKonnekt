import Foundation

/// The pairing rules, in one place.
///
/// A pairing request and a pairing answer are the same message. What the
/// phone means by it depends on where the two devices stand, so the state is
/// what tells the two apart.
///
/// The phone uses the same rules on its side, so the two agree without
/// saying anything else.
public struct Pairing: Sendable, Equatable {
    /// Where a pairing stands.
    public enum State: Sendable, Equatable {
        /// The two devices do not trust each other.
        case notPaired
        /// We asked the phone and are waiting for the answer.
        case requested
        /// The phone asked and the user has not answered yet.
        case requestedByPeer
        /// The two devices trust each other.
        case paired
    }

    /// What a pairing packet from the phone means.
    public enum Incoming: Sendable, Equatable {
        /// Nothing to do.
        case ignore
        /// The phone accepted our request.
        case accepted
        /// The phone turned our request down.
        case rejected
        /// The phone took back its own request, or unpaired us.
        case unpaired
        /// The phone wants to pair. The user has to answer.
        ///
        /// `replacesExistingTrust` is true when the phone was already trusted.
        /// The old trust must end before the new request is approved.
        case needsApproval(replacesExistingTrust: Bool)
        /// The clocks on the two devices are too far apart.
        case clockMismatch
    }

    /// How far the clocks of the two devices may be apart, in seconds.
    public static let clockTolerance = 30

    /// Where the pairing negotiation stands.
    public private(set) var state: State = .notPaired

    /// The timestamp of the request that started this pairing.
    ///
    /// The phone puts a timestamp in every pairing request it sends, and
    /// this app puts one in every request it sends. The two devices use the
    /// timestamp to work out the code they show while the user approves the
    /// pairing, so both sides have to keep the same one.
    public private(set) var requestTimestamp: Int?

    /// Whether a certificate is pinned for this phone.
    ///
    /// This is persisted trust, not the short negotiation that leads to it.
    /// The distinction matters after a restart: a phone can take back its
    /// trust even when there is no pairing request waiting on the Mac.
    public private(set) var isTrusted: Bool

    /// - Parameter isTrusted: Whether the phone's certificate is already
    ///   pinned. A restored trusted phone starts in the paired state.
    public init(isTrusted: Bool = false) {
        self.isTrusted = isTrusted
        self.state = isTrusted ? .paired : .notPaired
    }

    // MARK: - The packets

    /// The packet that asks the phone to pair.
    ///
    /// The timestamp lets the phone check that the clocks agree. The phone
    /// refuses a request that is more than half a minute away from its own
    /// clock.
    public static func request(now: Date = Date()) -> NetworkPacket {
        NetworkPacket(
            type: .pair,
            body: [
                "pair": .bool(true),
                "timestamp": .number(Double(Int(now.timeIntervalSince1970))),
            ]
        )
    }

    /// The packet that accepts a request the phone sent.
    ///
    /// It is the same message as a request. The phone knows the difference
    /// because it asked first.
    public static func accept() -> NetworkPacket {
        NetworkPacket(type: .pair, body: ["pair": .bool(true)])
    }

    /// The packet that turns a request down.
    public static func reject() -> NetworkPacket {
        NetworkPacket(type: .pair, body: ["pair": .bool(false)])
    }

    // MARK: - The steps

    /// Asks the phone to pair.
    public mutating func startRequesting(now: Date = Date()) -> NetworkPacket {
        state = .requested
        // This starts a negotiation. It does not revoke persisted trust.
        let stamp = Int(now.timeIntervalSince1970)
        requestTimestamp = stamp
        return Self.request(now: now)
    }

    /// The user said yes to a request the phone sent.
    public mutating func approve() -> NetworkPacket {
        state = .paired
        return Self.accept()
    }

    /// The user said no to a request the phone sent.
    public mutating func cancel() -> NetworkPacket {
        // Turning down a negotiation is not the same as revoking persisted
        // trust. The certificate store owns that decision.
        state = .notPaired
        return Self.reject()
    }

    /// The phone did not answer in time.
    public mutating func timeOut() {
        // A timeout ends the negotiation, not an existing trust relationship.
        state = .notPaired
    }

    /// Forgets a pairing.
    public mutating func reset() {
        state = .notPaired
        isTrusted = false
    }

    /// Records that the phone's certificate was saved.
    public mutating func markTrusted() {
        state = .paired
        isTrusted = true
    }

    /// Records that the phone's certificate is no longer trusted.
    ///
    /// The negotiation state can be kept when a trusted phone asks to pair
    /// again. The old trust ends at once, while the new request stays open.
    public mutating func markUntrusted(preservingNegotiation: Bool = false) {
        isTrusted = false
        if preservingNegotiation == false {
            state = .notPaired
        }
    }

    /// Reads a pairing packet from the phone.
    ///
    /// - Parameters:
    ///   - packet: The packet the phone sent.
    ///   - now: The current time, which the clock check uses.
    /// - Returns: What the packet means.
    public mutating func receive(_ packet: NetworkPacket, now: Date = Date()) -> Incoming {
        let wantsPair = packet.bool("pair") ?? false

        guard wantsPair else {
            if isTrusted {
                // The phone unpaired us. This is independent of whether a
                // pairing negotiation happened to be open on this Mac.
                state = .notPaired
                isTrusted = false
                return .unpaired
            }

            switch state {
            case .notPaired:
                // The phone turned down a request that was never made.
                return .ignore
            case .requested:
                state = .notPaired
                return .rejected
            case .requestedByPeer:
                // The phone took back its own request.
                state = .notPaired
                return .rejected
            case .paired:
                // The protocol answer was sent, but its certificate was not
                // saved. There is no persisted trust to revoke.
                state = .notPaired
                return .rejected
            }
        }

        switch state {
        case .requested:
            // The phone accepted our request.
            state = .paired
            return .accepted
        case .requestedByPeer:
            // A second request while the first one is open. Ignore it.
            return .ignore
        case .notPaired, .paired:
            // The phone wants to pair with us. The clock has to agree.
            guard let timestamp = packet.int("timestamp") else {
                state = .notPaired
                isTrusted = false
                return .clockMismatch
            }
            let current = Int(now.timeIntervalSince1970)
            guard abs(current - timestamp) <= Self.clockTolerance else {
                state = .notPaired
                isTrusted = false
                return .clockMismatch
            }

            let replacesExistingTrust = isTrusted
            isTrusted = false
            state = .requestedByPeer
            // The phone's request carries the timestamp that both sides use
            // to work out the code shown while the user approves the pairing.
            requestTimestamp = timestamp
            return .needsApproval(replacesExistingTrust: replacesExistingTrust)
        }
    }
}
