import Foundation

/// Rules for choosing and remembering a phone when more than one is paired.
///
/// The app keeps the selected phone for new work. A failed delivery keeps
/// the phone it was aimed at, so a retry cannot silently go to another
/// phone after the user changes the selection.
public enum DeviceRouting {
    /// The phone to use for new work.
    ///
    /// The selected phone is kept when it is still paired. Otherwise the
    /// first paired phone takes its place. An empty result means that no
    /// phone is paired.
    public static func selectedDeviceID(
        selected: String?,
        pairedDeviceIDs: [String]
    ) -> String? {
        if let selected,
           pairedDeviceIDs.contains(selected) {
            return selected
        }
        return pairedDeviceIDs.first
    }

    /// The phone a retry must go to.
    ///
    /// The original target always wins. A retry is never redirected to a
    /// phone the user selected after the first attempt. When there was no
    /// original target, the current selection is used.
    public static func retryDeviceID(
        original: String?,
        selected: String?,
        pairedDeviceIDs: [String]
    ) -> String? {
        if let original, original.isEmpty == false { return original }
        return selectedDeviceID(selected: selected, pairedDeviceIDs: pairedDeviceIDs)
    }

    /// The name and exact id of another phone known to the app.
    public struct PhoneIdentity: Sendable, Equatable {
        public let name: String
        public let deviceId: String

        public init(name: String, deviceId: String) {
            self.name = name
            self.deviceId = deviceId
        }
    }

    /// A clear label for the phone that owns a row.
    ///
    /// Phone names are not unique. `peers` contains every other phone CKonnekt
    /// still knows, including a removed phone whose old rows may still be
    /// shown. When one of them has the same name, a short stable part of the
    /// device id is added so the owner stays exact.
    ///
    /// The suffix starts at six characters. If two device ids happen to end in
    /// the same six characters, it is made longer until the labels are
    /// different. This keeps the common case short without letting two
    /// owners look alike.
    public static func ownerLabel(
        name: String,
        deviceId: String,
        peers: [PhoneIdentity]
    ) -> String {
        let sameNamePeers = peers.filter {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
        guard sameNamePeers.isEmpty == false else { return name }
        guard deviceId.isEmpty == false else { return name }

        let maximumLength = max(
            deviceId.count,
            sameNamePeers.map(\.deviceId.count).max() ?? 0
        )
        for length in 6...max(6, maximumLength) {
            let suffix = String(deviceId.suffix(length))
            let isDistinct = sameNamePeers.allSatisfy {
                String($0.deviceId.suffix(length)) != suffix
            }
            if isDistinct { return name + " · " + suffix }
        }

        // Two different phone records cannot have the same complete device
        // id. Keep the full id as the final, exact fallback.
        return name + " · " + deviceId
    }

    /// True when a stored record belongs to the phone that sent a packet.
    ///
    /// Ownership is exact. A record from an older CKonnekt has no phone id,
    /// so it is not treated as a wildcard: it can only be claimed by the
    /// deliberate one-phone ownership migration. Runtime packets never guess
    /// which phone an unowned record came from.
    public static func recordBelongs(
        storedDeviceID: String,
        incomingDeviceID: String
    ) -> Bool {
        storedDeviceID.isEmpty == false
            && incomingDeviceID.isEmpty == false
            && storedDeviceID == incomingDeviceID
    }
}
