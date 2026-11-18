import Foundation

/// The Bonjour and UDP details of the KDE Connect LAN protocol.
public enum LanProtocol {
    /// The mDNS service type the phone advertises.
    public static let serviceType = "_kdeconnect._udp"

    /// The mDNS domain.
    public static let domain = "local."

    /// The UDP port the phone broadcasts its identity packet on.
    public static let udpDiscoveryPort: UInt16 = 1716

    /// The first TCP port the phone may listen on.
    public static let minimumTCPPort: UInt16 = 1716

    /// The last TCP port the phone may listen on.
    public static let maximumTCPPort: UInt16 = 1764

    /// The first port used for payload transfers.
    public static let payloadTransferMinimumPort: UInt16 = 1739

    /// The largest packet the phone accepts.
    public static let maximumPacketSize = 32 * 1024 * 1024

    /// How long to wait for the phone's reply to an identity packet.
    public static let identityTimeout: TimeInterval = 10

    /// The TXT records a device advertises over mDNS.
    public struct TXTRecord: Sendable, Equatable {
        /// The device id. The mDNS instance name is the device id too.
        public let id: String
        /// The device name.
        public let name: String
        /// The kind of device.
        public let type: String
        /// The protocol version.
        public let protocolVersion: Int

        public init(id: String, name: String, type: String, protocolVersion: Int) {
            self.id = id
            self.name = name
            self.type = type
            self.protocolVersion = protocolVersion
        }

        /// Reads the TXT record the phone advertises.
        ///
        /// A missing `protocol` record means version 0, which is older than
        /// anything this app speaks, so it is reported as such rather than
        /// crashing the parser.
        public init?(txtRecord: [String: String]) {
            guard let id = txtRecord["id"], !id.isEmpty,
                  let name = txtRecord["name"]
            else { return nil }
            self.id = id
            self.name = name
            type = txtRecord["type"] ?? "unknown"
            protocolVersion = Int(txtRecord["protocol"] ?? "") ?? 0
        }

        /// The TXT record this app advertises.
        public var advertised: [String: String] {
            [
                "id": id,
                "name": name,
                "type": type,
                "protocol": String(protocolVersion),
            ]
        }
    }
}

/// The pairing packets, and what they mean.
public enum Pairing {
    /// The result of a pairing exchange.
    public enum State: Sendable, Equatable {
        /// Not paired.
        case notPaired
        /// We asked the phone to pair and it has not answered yet.
        case requested
        /// The phone asked to pair and is waiting for the user.
        case requestedByPeer
        /// Paired.
        case paired
        /// The phone rejected the request.
        case rejected
        /// The request timed out.
        case timedOut
        /// The clocks differ too much for the exchange to be safe.
        case clocksDoNotMatch
    }

    /// The packet that asks the phone to pair.
    public static func request(now: Date = .now) -> NetworkPacket {
        NetworkPacket(
            type: .pair,
            body: [
                "pair": .bool(true),
                "timestamp": .number(Double(Int(now.timeIntervalSince1970))),
            ]
        )
    }

    /// The packet that accepts a pairing request.
    public static func accept(now: Date = .now) -> NetworkPacket {
        request(now: now)
    }

    /// The packet that refuses a pairing request.
    public static func reject() -> NetworkPacket {
        NetworkPacket(type: .pair, body: ["pair": .bool(false)])
    }

    /// How far apart the clocks may be, in seconds.
    ///
    /// The phone refuses a request whose timestamp is outside this window.
    public static let allowedClockDifference: TimeInterval = 30
}
