import Foundation

/// What can go wrong on a link to a phone.
public enum LinkError: LocalizedError, Sendable, Equatable {
    /// The peer did not present a certificate.
    case noPeerCertificate
    /// The peer's certificate is not the one we expected.
    case certificateRejected
    /// The peer's identity could not be read.
    case unreadableIdentity
    /// The peer changed its device id in the middle of the handshake.
    case deviceIdChanged
    /// The peer changed its protocol version in the middle of the handshake.
    case protocolVersionChanged
    /// The peer sent something we could not read.
    case malformedPacket
    /// The link timed out.
    case timedOut
    /// The link was closed.
    case closed
    /// The link failed for a reason the transport gave us.
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .noPeerCertificate:
            "The other device did not send a certificate."
        case .certificateRejected:
            "The other device sent a certificate we do not trust."
        case .unreadableIdentity:
            "The other device sent an identity we could not read."
        case .deviceIdChanged:
            "The other device changed its id during the handshake."
        case .protocolVersionChanged:
            "The other device changed its protocol version during the handshake."
        case .malformedPacket:
            "The other device sent a packet we could not read."
        case .timedOut:
            "The connection to the other device timed out."
        case .closed:
            "The connection to the other device closed."
        case .transport(let reason):
            reason
        }
    }
}
