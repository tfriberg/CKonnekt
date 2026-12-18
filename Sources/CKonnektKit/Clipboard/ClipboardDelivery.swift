import Foundation

/// Keeps phone clipboard freshness separate for every phone.
///
/// A `kdeconnect.clipboard.connect` timestamp belongs to the phone that sent
/// it. Comparing that timestamp with the Mac clock is invalid: the two
/// clocks can differ, and several phones can use different clocks. The
/// newest timestamp is therefore kept per phone. The Mac's own clipboard
/// timestamp is recorded separately and is never used to judge a phone's
/// timestamp.
public struct ClipboardFreshness: Sendable, Equatable {
    /// The newest clipboard timestamp received from each phone.
    private var phoneUpdatedAtByDevice: [String: Date] = [:]

    /// When the Mac clipboard itself last changed.
    public private(set) var localUpdatedAt: Date?

    /// The newest timestamp received from each phone.
    ///
    /// The app keeps this so a phone cannot replay an old timestamp after
    /// CKonnekt has restarted.
    public var phoneTimestamps: [String: Date] {
        phoneUpdatedAtByDevice
    }

    public init(phoneTimestamps: [String: Date] = [:]) {
        phoneUpdatedAtByDevice = phoneTimestamps
    }

    /// True when a timestamp from one phone is not older than that phone's
    /// last timestamp.
    ///
    /// Equal timestamps are accepted, matching stock KDE Connect Android.
    /// A timestamp from another phone is independent and is always compared
    /// only with that phone's own history.
    public func accepts(phoneUpdatedAt: Date, from deviceId: String) -> Bool {
        guard let current = phoneUpdatedAtByDevice[deviceId] else { return true }
        return phoneUpdatedAt >= current
    }

    /// Records a phone timestamp after its clipboard value was accepted.
    public mutating func recordPhoneUpdate(_ updatedAt: Date, from deviceId: String) {
        guard accepts(phoneUpdatedAt: updatedAt, from: deviceId) else { return }
        phoneUpdatedAtByDevice[deviceId] = updatedAt
    }

    /// Forgets one phone's timestamp history.
    ///
    /// Removing a phone ends that trust relationship. A later pairing starts
    /// a fresh history for the same device id.
    public mutating func removePhone(_ deviceId: String) {
        phoneUpdatedAtByDevice.removeValue(forKey: deviceId)
    }

    /// Records a change made on the Mac, using the Mac's own clock.
    public mutating func recordLocalUpdate(at updatedAt: Date = Date.now) {
        localUpdatedAt = updatedAt
    }
}

/// What happened when CKonnekt last tried to put the clipboard on the phone.
///
/// The KDE Connect clipboard protocol has no acknowledgement from Android, so
/// `sent` means that the packet or payload left the Mac over the live link.
/// It does not claim that Android has already shown the value in a paste menu.
public enum ClipboardDeliveryState: Equatable, Sendable {
    /// Nothing has been sent from this app session.
    case idle

    /// A payload transfer is on its way.
    case sending

    /// The packet or payload was written to the live link.
    case sent

    /// The payload did not leave the Mac.
    case failed(String)
}

/// What kind of clipboard transfer the last attempt used.
///
/// Android handles text directly on its clipboard. An image cannot reach the
/// stock Android clipboard; it is shared as a file instead. A phone that
/// advertises the clipboard-file packet can receive the image through that
/// packet.
public enum ClipboardDeliveryKind: Equatable, Sendable {
    case text
    case imageClipboard
    case imageFile
}

/// The clipboard value that is waiting to be sent or sent again.
public enum ClipboardPayload: Equatable, Sendable {
    case text(String)
    case image(data: Data, filename: String)
}

/// A clipboard send that can be tried again.
///
/// The target phone is part of the pending send. Changing the selected phone
/// must not make Retry send the old value to a different phone.
public struct PendingClipboardSend: Equatable, Sendable {
    /// A stable id for this attempt.
    ///
    /// Several clipboard transfers can be on their way at once, so the
    /// attempt id keeps their states and retries apart.
    public let id: UUID

    /// The value to send.
    public let payload: ClipboardPayload

    /// The phone the first attempt was aimed at.
    ///
    /// It is empty when there was no paired phone to aim at.
    public let deviceId: String?

    /// The transfer id, for a payload whose completion arrives later.
    public let transferId: String?

    /// How the phone receives this value.
    public let deliveryKind: ClipboardDeliveryKind

    public init(
        id: UUID = UUID(),
        payload: ClipboardPayload,
        deviceId: String? = nil,
        transferId: String? = nil,
        deliveryKind: ClipboardDeliveryKind
    ) {
        self.id = id
        self.payload = payload
        self.deviceId = deviceId
        self.transferId = transferId
        self.deliveryKind = deliveryKind
    }
}
