import Foundation

/// The packets the Mac sends to the phone about its calls.
public enum TelephonyRequests {
    /// Asks the phone to mute its ringer.
    ///
    /// The stock Android telephony plugin expects this packet to have an
    /// empty body. It mutes the ring stream and unmutes it again when the
    /// call ends.
    public static func muteRinger() -> NetworkPacket {
        NetworkPacket(type: .telephonyRequestMute)
    }
}
