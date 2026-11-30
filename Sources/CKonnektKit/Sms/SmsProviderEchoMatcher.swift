import Foundation

/// One Mac-side SMS attempt that an Android provider echo may belong to.
public struct SmsProviderAttempt: Equatable, Sendable {
    /// The stable id of the local message row.
    public let id: UUID
    /// The exact text sent to the phone.
    public let body: String
    /// The conversation's recipient address.
    public let address: String
    /// The local delivery state.
    public let deliveryState: String
    /// Android's provider id, when CKonnekt has seen one for this attempt.
    public let providerId: String
    /// Provider ids from older attempts of the same bubble.
    public let retiredProviderIds: [String]
    /// True when an older attempt had no provider id.
    ///
    /// The stock protocol has no request id in its echo. A matching provider
    /// row cannot then be assigned to the older attempt or the repeated one.
    public let hasUnattributedProviderAttempt: Bool
    /// When the latest local attempt began, on the Mac's own clock.
    ///
    /// Two texts with the same words cannot be told apart by the protocol.
    /// The phone sends its rows newest first, so the newest attempt is the
    /// one the newest row belongs to.
    public let attemptedAt: Date

    public init(
        id: UUID,
        body: String,
        address: String,
        deliveryState: String,
        providerId: String,
        retiredProviderIds: [String],
        hasUnattributedProviderAttempt: Bool,
        attemptedAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.id = id
        self.body = body
        self.address = address
        self.deliveryState = deliveryState
        self.providerId = providerId
        self.retiredProviderIds = retiredProviderIds
        self.hasUnattributedProviderAttempt = hasUnattributedProviderAttempt
        self.attemptedAt = attemptedAt
    }
}

/// How an Android provider echo belongs to a Mac-side SMS attempt.
public enum SmsProviderEchoMatch: Equatable, Sendable {
    /// No local attempt owns this echo.
    case none
    /// The echo names the current attempt of this bubble.
    case current(UUID)
    /// The echo names an older attempt that was sent again.
    case retired
    /// The echo matches a retry whose earlier attempt had no provider id.
    case unattributed(UUID)
    /// More than one identical bubble could own the echo.
    case ambiguous
}

/// Matches stock Android's SMS-provider echo to a Mac-side attempt.
///
/// Android's request and echo have no Mac attempt id. CKonnekt therefore uses
/// the exact provider id when it has one and falls back to the text,
/// recipient, and phone. It never guesses between two identical attempts.
public enum SmsProviderEchoMatcher {
    /// Finds the local attempt that owns one provider echo.
    ///
    /// - Parameters:
    ///   - echoBody: The text in Android's provider row.
    ///   - echoAddress: The recipient in Android's provider row.
    ///   - providerId: Android's provider-row id.
    ///   - attempts: The local attempts from this phone.
    /// - Returns: The attempt that owns the echo, or why it cannot be assigned.
    public static func match(
        echoBody: String,
        echoAddress: String,
        providerId: String,
        attempts: [SmsProviderAttempt]
    ) -> SmsProviderEchoMatch {
        let waiting = attempts.filter {
            $0.body == echoBody && isWaiting($0.deliveryState)
        }

        if providerId.isEmpty == false,
           let exact = waiting.first(where: { candidate in
               candidate.providerId == providerId
                   && addressMatches(candidate.address, echoAddress)
           })
        {
            return .current(exact.id)
        }

        if providerId.isEmpty == false,
           waiting.contains(where: { candidate in
               candidate.retiredProviderIds.contains(providerId)
                   && addressMatches(candidate.address, echoAddress)
           })
        {
            return .retired
        }

        // When the phone names a number, it is part of the match. Falling
        // back to another number would put this provider status on the wrong
        // conversation. Only an echo without a number may use body alone.
        let candidates = echoAddress.isEmpty
            ? waiting
            : waiting.filter { PhoneNumber.same($0.address, echoAddress) }
        switch candidates.count {
        case 0:
            return .none
        case 1:
            let candidate = candidates[0]
            return candidate.hasUnattributedProviderAttempt
                ? .unattributed(candidate.id)
                : .current(candidate.id)
        default:
            // Two bubbles carry the same words, so the protocol cannot say
            // which one the phone's row belongs to. The phone sends its rows
            // newest first, so the newest row is the newest attempt's. The
            // older bubble keeps waiting for its own row.
            let newest = candidates.max { $0.attemptedAt < $1.attemptedAt }
            guard let newest else { return .ambiguous }
            let sameMoment = candidates.filter { $0.attemptedAt == newest.attemptedAt }
            guard sameMoment.count == 1 else { return .ambiguous }
            return newest.hasUnattributedProviderAttempt
                ? .unattributed(newest.id)
                : .current(newest.id)
        }
    }

    /// True while a local attempt may still receive a provider status.
    private static func isWaiting(_ state: String) -> Bool {
        SmsDelivery.mayStillBeConfirmed(state)
    }

    /// True when a provider id may be used for this recipient.
    private static func addressMatches(_ candidate: String, _ echo: String) -> Bool {
        echo.isEmpty
            || candidate.isEmpty
            || PhoneNumber.same(candidate, echo)
    }
}
