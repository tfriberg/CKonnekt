import Foundation

/// What a text bubble says about the text getting there.
///
/// KDE Connect has no separate delivery acknowledgement for SMS. The only
/// evidence from stock Android is the echo of its own message database:
/// Android type 2 means Android's local SMS provider marked the row sent,
/// types 4 and 6 mean that Android is still working on it, and type 5 means
/// that Android failed it.
///
/// These states therefore keep three different facts apart:
///
/// - `queued`: the Mac made the bubble but has not put it on the wire yet.
///   The text goes out when the phone is back.
/// - `sending`: the packet left the Mac, but Android has not reported a
///   matching provider status.
/// - `androidSending`: Android reported that its local SMS provider still has
///   the text in progress.
/// - `sent`: Android reported its local provider record as sent. This is not
///   a carrier-level recipient-delivery receipt.
/// - `failed`: the packet never left the Mac.
/// - `androidFailed`: Android reported that its local SMS provider failed the
///   text.
/// - `unconfirmed`: the packet left the Mac, but Android did not report a
///   matching status in time. The text may still send, so sending it again
///   can deliver it twice.
/// - `phoneHasIt`: the phone's own copy of the text came back to the Mac. The
///   phone's message database holds a row with these words, so the phone has
///   the text. This is the only proof there is; the protocol has no receipt.
/// - `draft`: Android still has the text as a draft. It is not a sent copy.
public enum SmsDelivery: String, Sendable {
    /// The bubble is waiting for the phone.
    ///
    /// The packet has not left the Mac, so the text goes out as soon as the
    /// phone is back. The phone's rows cannot say anything about it yet.
    case queued = "queued"

    /// The packet left the Mac; Android has not reported a matching status.
    case sending = "sending"

    /// Android reported that its local SMS provider is still sending.
    case androidSending = "androidSending"

    /// Android reported its local SMS-provider record as sent.
    case sent = "sent"

    /// Android still has the text as a draft.
    case draft = "draft"

    /// The packet did not leave the Mac.
    case failed = "failed"

    /// Android reported that its local SMS provider failed the text.
    case androidFailed = "androidFailed"

    /// The packet left the Mac, but Android has not reported a matching
    /// provider status in time.
    case unconfirmed = "unconfirmed"

    /// The phone's own copy of the text came back to the Mac.
    ///
    /// The phone's message database holds a row with these words. In a
    /// conversation with the phone's own number that row is the network's
    /// delivery of the text back to the phone, so the phone has the text.
    case phoneHasIt = "phoneHasIt"

    /// How long a text may wait for Android before it is called unconfirmed.
    ///
    /// The timeout does not prove that the text failed. It only means there is
    /// no Android confirmation yet, so the wording must not claim that the
    /// text was not sent.
    public static let timeout: TimeInterval = 30

    /// The reason shown when Android did not report a status in time.
    ///
    /// The request left the Mac, so this is not a claim that the text failed.
    /// Android may still send it, and sending it again can therefore deliver
    /// it twice.
    public static let unconfirmedReason =
        "Android status is unavailable for this text. It may still send; sending again can deliver it twice."

    /// The reason shown when the phone's own copy of the text came back.
    ///
    /// The phone's message database holds a row with these words, so the text
    /// is on the phone. There is nothing to send again.
    public static let phoneHasItReason =
        "The phone's own copy of this text came back."

    /// The reason shown while the text waits for the phone.
    ///
    /// The phone was away when the text was written. It goes out as soon as
    /// the phone is back, so nothing is lost.
    public static let queuedReason =
        "The phone was away when this was written. The text goes out as soon as the phone is back."

    /// The reason shown while Android reports that the text is still sending.
    ///
    /// The provider still owns the message, so sending it again can create a
    /// duplicate. The warning says that without implying that the user must
    /// act on the phone.
    public static let androidSendingReason =
        "Android reports that this text is still sending. Sending it again can deliver it twice."

    /// The reason shown when a provider record cannot be assigned to one attempt.
    ///
    /// The stock protocol does not put a request id in the SMS request or in
    /// Android's echo. When an earlier attempt timed out before its provider
    /// id was known, a matching record may belong to either attempt.
    public static let unattributedProviderReason =
        "Android sent a matching record, but CKonnekt cannot tell whether it belongs to the earlier or repeated attempt."

    /// The reason shown when the app closed before a queued text went out.
    ///
    /// The text waits for the phone, so a restart does not lose it. The
    /// reason is the same one a text that is still waiting carries.
    public static let queuedInterruptedReason = queuedReason

    /// The title shown for a delivery state.
    ///
    /// The titles keep the transport fact and Android's provider status
    /// separate. In particular, `sent` means Android reported its local SMS
    /// record as sent; it is not a carrier-level recipient receipt.
    public static func title(for state: String) -> String {
        guard let current = SmsDelivery(rawValue: state) else { return state }
        switch current {
        case .queued: return "Waiting for the phone"
        case .sending: return "Sent from Mac"
        case .androidSending: return "Android is sending"
        case .sent: return "Android reported sent"
        case .draft: return "Draft on the phone"
        case .failed: return "Not sent"
        case .androidFailed: return "Android reported failure"
        case .unconfirmed: return "Android status unavailable"
        case .phoneHasIt: return "The phone has this text"
        }
    }

    /// The short status a bubble shows.
    ///
    /// The bubble carries one word, so a conversation can be read at a
    /// glance. The full explanation lives in the tooltip and in the
    /// confirmation before a text is sent again.
    ///
    /// The words are deliberately few. **sent** means the phone has the text
    /// (Android's provider said so, or the phone's own copy came back),
    /// **unknown** means nobody said, and **not sent** means the text never
    /// left the Mac.
    public static func shortStatus(for state: String) -> String {
        switch SmsDelivery(rawValue: state) {
        case .queued: return "waiting"
        case .sending, .androidSending: return "sending"
        case .sent, .phoneHasIt: return "sent"
        case .unconfirmed: return "unknown"
        case .failed, .androidFailed: return "not sent"
        case .draft: return "draft"
        case nil: return state
        }
    }

    /// The full explanation of a state.
    ///
    /// This is what the tooltip says and what VoiceOver reads. It is not
    /// drawn under the bubble: a paragraph under every bubble makes a
    /// conversation hard to read.
    public static func explanation(for state: String, error: String = "") -> String {
        switch SmsDelivery(rawValue: state) {
        case .queued:
            return error.isEmpty ? queuedReason : error
        case .sending:
            return "The text is on its way to the phone."
        case .androidSending:
            return error.isEmpty ? androidSendingReason : error
        case .sent:
            return "Android reported its local SMS record as sent. This is not recipient delivery confirmation."
        case .phoneHasIt:
            return error.isEmpty ? phoneHasItReason : error
        case .draft:
            return "The phone still has this text as a draft. It is not a sent copy."
        case .failed:
            return error.isEmpty ? "The text never left the Mac." : error
        case .androidFailed:
            return error.isEmpty ? "Android reported that its local SMS provider failed the text." : error
        case .unconfirmed:
            return error.isEmpty ? unconfirmedReason : error
        case nil:
            return error
        }
    }

    /// The warning shown before a text is sent again.
    ///
    /// A text that is only unknown may still be on its way, so it can arrive
    /// twice. A text that failed cannot arrive twice.
    public static func resendWarning(for state: String) -> String {
        switch SmsDelivery(rawValue: state) {
        case .failed, .androidFailed:
            return "This text did not reach the phone, so sending it again cannot deliver it twice."
        default:
            return "The phone may still get the first copy, so this text can arrive twice."
        }
    }

    /// The action shown when a text can be put on the wire again.
    ///
    /// **Send again** is reserved for states where the first copy may still
    /// deliver. A known transport or Android failure cannot duplicate a text,
    /// so it uses **Try again** instead.
    public static func resendTitle(for state: String) -> String {
        switch SmsDelivery(rawValue: state) {
        case .androidSending, .unconfirmed:
            return "Send again"
        case .failed, .androidFailed:
            return "Try again"
        default:
            return "Send again"
        }
    }

    /// The state a text should show after a restart or a timeout.
    ///
    /// - Parameters:
    ///   - now: the state the text has now
    ///   - waited: how long the text has been on its way, in seconds
    /// - Returns: the state to show
    public static func state(now: String, waited: TimeInterval) -> String {
        guard let current = SmsDelivery(rawValue: now) else { return now }
        switch current {
        case .sent, .failed, .androidFailed, .unconfirmed, .draft, .androidSending, .phoneHasIt:
            // A state that is settled stays settled.
            return current.rawValue
        case .queued:
            // A queued text waits for the phone. It is still waiting after
            // any length of time, and after a restart.
            return current.rawValue
        case .sending:
            if waited >= timeout { return SmsDelivery.unconfirmed.rawValue }
            return current.rawValue
        }
    }

    /// True when the text is waiting for the phone to come back.
    public static func isQueued(_ state: String) -> Bool {
        state == SmsDelivery.queued.rawValue
    }

    /// True when the text left the Mac and the phone never reported a status.
    ///
    /// These are the texts that may never have reached the phone. The Mac
    /// never sends them again on its own, because a missing status does not
    /// prove that the phone never had them.
    public static func wasNotConfirmed(_ state: String) -> Bool {
        state == SmsDelivery.sending.rawValue
            || state == SmsDelivery.unconfirmed.rawValue
    }

    /// True when the text is still waiting for Android.
    public static func isWaiting(_ state: String) -> Bool {
        state == SmsDelivery.sending.rawValue
    }

    /// True when the phone's own copy of the text may still confirm it.
    ///
    /// The phone answers a request for a conversation with the texts it has,
    /// and a text the Mac sent is among them. That answer can confirm a text
    /// that is on its way, and also one that was called unconfirmed or
    /// failed, because the phone may have sent it after all.
    ///
    /// A text that is still queued cannot be confirmed. It never left the
    /// Mac, so the phone cannot have it yet, and a row with the same words
    /// belongs to something else.
    public static func mayStillBeConfirmed(_ state: String) -> Bool {
        state == SmsDelivery.sending.rawValue
            || state == SmsDelivery.androidSending.rawValue
            || state == SmsDelivery.failed.rawValue
            || state == SmsDelivery.androidFailed.rawValue
            || state == SmsDelivery.unconfirmed.rawValue
    }

    /// True when the phone's own copy of the text may still say something new.
    ///
    /// A text the Mac never got onto the wire cannot be confirmed, and a
    /// text Android itself called failed has already been answered. This is
    /// the set of texts that are worth asking the phone about.
    public static func isWaitingForThePhone(_ state: String) -> Bool {
        state == SmsDelivery.sending.rawValue
            || state == SmsDelivery.androidSending.rawValue
            || state == SmsDelivery.unconfirmed.rawValue
    }

    /// True when the phone's own copy of a text may still belong to a text in
    /// this state.
    ///
    /// A text that never left the Mac cannot have a copy on the phone, and a
    /// draft is not a sent copy. Every other state can have one: the phone
    /// may still be working on the text, may have reported it sent, may have
    /// said nothing at all, or may already hold the copy the Mac is now
    /// looking at.
    public static func mayCarryAPhoneCopy(_ state: String) -> Bool {
        switch SmsDelivery(rawValue: state) {
        case .sending, .androidSending, .sent, .androidFailed, .unconfirmed, .phoneHasIt:
            return true
        case .queued, .failed, .draft:
            return false
        case nil:
            return false
        }
    }

    /// True while the text can still get a status from the phone.
    ///
    /// This is the set of texts that make a conversation worth asking for
    /// again while it is open. A text that waits for the phone to come back
    /// is not in it: it has not gone out yet, so there is nothing to ask
    /// about. A text the phone never answered is not in it either: the phone
    /// has had its chance and has said everything it will say. The stock
    /// desktop client works the same way. It asks for a conversation again
    /// while a text is on its way, and again when the phone comes back, and
    /// it does not keep asking for a text the phone never answered.
    public static func isOnItsWay(_ state: String) -> Bool {
        state == SmsDelivery.sending.rawValue
            || state == SmsDelivery.androidSending.rawValue
    }

    /// True when the user may send the text again from its bubble.
    public static func isRetryable(_ state: String) -> Bool {
        state == SmsDelivery.failed.rawValue
            || state == SmsDelivery.androidFailed.rawValue
            || state == SmsDelivery.androidSending.rawValue
            || state == SmsDelivery.unconfirmed.rawValue
    }

    /// True only when Android reported its local provider record as sent.
    public static func isAndroidReportedSent(_ state: String) -> Bool {
        state == SmsDelivery.sent.rawValue
    }

    /// The delivery status the user may see for a message.
    ///
    /// Delivery describes a text sent from the Mac. A message that came in
    /// has no outgoing delivery to report, even when an older store gave it
    /// the value `sent`. Keeping that rule here prevents a received bubble
    /// from claiming that Android confirmed it.
    public static func status(for state: String, isOutgoing: Bool) -> SmsDelivery? {
        guard isOutgoing else { return nil }
        return SmsDelivery(rawValue: state)
    }
}
