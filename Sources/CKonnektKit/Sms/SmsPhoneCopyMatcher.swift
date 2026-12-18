import Foundation

/// A Mac-side text that a phone's own copy of the text may belong to.
public struct SmsPhoneCopyCandidate: Equatable, Sendable {
    /// The stable id of the local message row.
    public let id: UUID
    /// The exact text sent to the phone.
    public let body: String
    /// The conversation's recipient address.
    public let address: String
    /// The local delivery state.
    public let deliveryState: String
    /// The phone's id for the row this bubble already stands for.
    public let providerId: String
    /// Phone ids this bubble already knows about.
    public let retiredProviderIds: [String]
    /// When the Mac put this text on the wire, on the Mac's own clock.
    ///
    /// The phone's copy of a text comes back while the phone is still
    /// answering for that text. This is the moment the copy is measured from.
    public let wentOnTheWireAt: Date?

    public init(
        id: UUID,
        body: String,
        address: String,
        deliveryState: String,
        providerId: String = "",
        retiredProviderIds: [String] = [],
        wentOnTheWireAt: Date? = nil
    ) {
        self.id = id
        self.body = body
        self.address = address
        self.deliveryState = deliveryState
        self.providerId = providerId
        self.retiredProviderIds = retiredProviderIds
        self.wentOnTheWireAt = wentOnTheWireAt
    }
}

/// How the phone's own copy of a text belongs to a Mac-side text.
public enum SmsPhoneCopyMatch: Equatable, Sendable {
    /// No local text owns this copy.
    case none
    /// The copy is the phone's own copy of this text.
    case current(UUID)
    /// More than one identical bubble could own the copy.
    case ambiguous
}

/// Matches the phone's own copy of a text the Mac sent.
///
/// The stock protocol cannot say that a row is the phone's copy of a text
/// that came from the Mac. Android's provider writes such a row as an
/// incoming message when the network delivers the text back to the phone,
/// which is what happens in a conversation with the phone's own number.
///
/// The copy therefore belongs to a Mac-side text when the words are the same,
/// the conversation is the same, and the copy comes back while the phone is
/// still answering for that text. The Mac never guesses between two
/// identical bubbles.
public enum SmsPhoneCopyMatcher {
    /// How long after a send the phone's own copy may still be that text.
    ///
    /// The phone answers for a text within a second or two. The window is
    /// generous enough for a phone that is busy, and short enough that a
    /// reply with the same words is not mistaken for the text itself.
    public static let window: TimeInterval = 120

    /// Finds the Mac-side text that owns one phone copy.
    ///
    /// - Parameters:
    ///   - copyBody: The words in the phone's row.
    ///   - copyAddress: The number in the phone's row.
    ///   - providerId: The phone's id for the row.
    ///   - arrivedAt: When the Mac received the row, on the Mac's own clock.
    ///   - candidates: The texts the Mac sent to this phone.
    /// - Returns: The text that owns the copy, or why it cannot be assigned.
    public static func match(
        copyBody: String,
        copyAddress: String,
        providerId: String,
        arrivedAt: Date,
        candidates: [SmsPhoneCopyCandidate]
    ) -> SmsPhoneCopyMatch {
        // A row the bubble already knows about is that bubble's own copy.
        // It is never a new message, however late it comes back.
        if providerId.isEmpty == false,
           let known = candidates.first(where: { candidate in
               candidate.providerId == providerId
                   || candidate.retiredProviderIds.contains(providerId)
           })
        {
            return .current(known.id)
        }

        let fits = candidates.filter { candidate in
            guard candidate.body == copyBody else { return false }
            guard sameAddress(candidate.address, copyAddress) else { return false }
            guard SmsDelivery.mayCarryAPhoneCopy(candidate.deliveryState) else { return false }
            guard let sentAt = candidate.wentOnTheWireAt else { return false }
            let elapsed = arrivedAt.timeIntervalSince(sentAt)
            return elapsed >= -1 && elapsed <= window
        }

        switch fits.count {
        case 0:
            return .none
        case 1:
            return .current(fits[0].id)
        default:
            // Two bubbles carry the same words, so the protocol cannot say
            // which one the phone's copy belongs to. The older bubble keeps
            // waiting for its own row.
            return .ambiguous
        }
    }

    /// True when the copy may be about the same conversation.
    ///
    /// A row without a number can only be matched by its words. A row with a
    /// number belongs to the conversation of that number.
    private static func sameAddress(_ candidate: String, _ copy: String) -> Bool {
        if copy.isEmpty { return true }
        if candidate.isEmpty { return false }
        return PhoneNumber.same(candidate, copy)
    }
}
