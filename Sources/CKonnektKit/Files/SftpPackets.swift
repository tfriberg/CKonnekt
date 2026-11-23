import Foundation

/// The phone's file server.
///
/// The phone runs an SFTP server of its own. The Mac asks it to start, and
/// the phone answers with the address, the port and the password to reach
/// it with.
public struct SftpServer: Sendable, Equatable {
    /// The address the phone's server listens on.
    public let host: String
    /// The port the phone's server listens on.
    public let port: UInt16
    /// The name to log in with.
    public let user: String
    /// The password to log in with.
    public let password: String
    /// The folder the phone opens first.
    public let path: String
    /// The folders the phone shares, when it shares more than one.
    public let paths: [String]
    /// The names of those folders.
    public let pathNames: [String]

    public init(
        host: String,
        port: UInt16,
        user: String,
        password: String,
        path: String = "/",
        paths: [String] = [],
        pathNames: [String] = []
    ) {
        self.host = host
        self.port = port
        self.user = user
        self.password = password
        self.path = path
        self.paths = paths
        self.pathNames = pathNames
    }

    /// The folders the phone shares, with their names.
    ///
    /// A phone that shares one folder gives one name for it. A phone that
    /// shares several gives a name for each.
    public var places: [(name: String, path: String)] {
        guard paths.isEmpty == false else {
            let name = pathNames.first ?? "Phone"
            return [(name: name, path: path)]
        }
        return zip(paths, pathNames).map { (name: $1, path: $0) }
    }
}

/// The packets for the phone's file server.
public enum SftpPackets {
    /// Asks the phone to start its file server.
    ///
    /// The phone answers with a `kdeconnect.sftp` packet that says where
    /// the server is and how to log in.
    public static func startBrowsing() -> NetworkPacket {
        var packet = NetworkPacket(type: .sftpRequest)
        packet["startBrowsing"] = .bool(true)
        return packet
    }

    /// Reads the phone's answer.
    ///
    /// The phone may also answer with an error, when it has no folder to
    /// share or no permission to read one.
    public static func parse(_ packet: NetworkPacket) -> SftpServer? {
        guard packet.type == NetworkPacket.PacketType.sftp.rawValue else { return nil }
        guard let host = packet.string("ip"), host.isEmpty == false,
              let port = packet.int("port").map({ UInt16(clamping: $0) }),
              let user = packet.string("user"),
              let password = packet.string("password")
        else { return nil }
        return SftpServer(
            host: host,
            port: port,
            user: user,
            password: password,
            path: packet.string("path") ?? "/",
            paths: packet.strings("multiPaths") ?? [],
            pathNames: packet.strings("pathNames") ?? []
        )
    }

    /// The reason the phone gave for not sharing its files.
    public static func error(in packet: NetworkPacket) -> String? {
        guard packet.type == NetworkPacket.PacketType.sftp.rawValue else { return nil }
        return packet.string("errorMessage")
    }
}
