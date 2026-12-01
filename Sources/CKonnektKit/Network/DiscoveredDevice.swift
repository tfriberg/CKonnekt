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
    ///
    /// The broadcast path gives a plain address. The Bonjour path gives the
    /// name the phone announces on the network.
    public let host: String
    /// The TCP port the phone listens on.
    public let port: UInt16
    /// The name the phone announces on the network.
    ///
    /// The name is kept next to the address, because the address goes stale
    /// when the phone's WiFi flaps and the name does not. The name is looked
    /// up only when the address cannot be reached.
    public let hostName: String

    public init(
        id: String,
        name: String,
        type: String,
        protocolVersion: Int,
        host: String,
        port: UInt16,
        hostName: String = ""
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.protocolVersion = protocolVersion
        self.host = host
        self.port = port
        self.hostName = hostName
    }

    /// The places the phone may be at, the best one first.
    ///
    /// The address comes first, because it is where the phone was heard. The
    /// name comes second, because the phone's address changes when its WiFi
    /// flaps and the name does not. The stock desktop client dials the
    /// address it heard the phone at, and resolves the name when it has to.
    public var hosts: [String] {
        var hosts: [String] = []
        if host.isEmpty == false { hosts.append(host) }
        if hostName.isEmpty == false, hosts.contains(hostName) == false {
            hosts.append(hostName)
        }
        return hosts
    }
}
