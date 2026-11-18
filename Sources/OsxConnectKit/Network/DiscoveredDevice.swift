import Foundation

/// A phone we found on the local network.
///
/// The same device can be found twice, once through Bonjour and once through
/// the UDP broadcast. Both paths end up here, with the address and the port
/// the phone listens on.
public struct DiscoveredDevice: Sendable, Equatable {
    /// The device id. The phone uses the same id for the Bonjour service
    /// name, for the certificate and for the identity packet.
    public let id: String
    /// The name the phone shows.
    public let name: String
    /// The kind of device, such as `phone` or `tablet`.
    public let type: String
    /// The protocol version the phone speaks.
    public let protocolVersion: Int
    /// The address the phone listens on.
    public let host: String
    /// The TCP port the phone listens on.
    public let port: UInt16

    public init(
        id: String,
        name: String,
        type: String,
        protocolVersion: Int,
        host: String,
        port: UInt16
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.protocolVersion = protocolVersion
        self.host = host
        self.port = port
    }
}
