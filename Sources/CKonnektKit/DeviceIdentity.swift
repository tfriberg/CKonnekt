import Foundation

/// The identity this app presents to a phone, and the one it reads from one.
///
/// The phone checks that the certificate common name matches the device id in
/// the identity packet, so the two must agree.
public struct DeviceIdentity: Sendable, Equatable {
    /// The kind of device.
    public enum DeviceType: String, Sendable {
        case desktop, laptop, phone, tablet, tv
    }

    /// The device id. The phone accepts 32 to 38 characters of letters,
    /// digits, underscore and dash.
    public let id: String
    /// The name shown on the other device.
    public let name: String
    /// The kind of device.
    public let type: DeviceType
    /// The protocol version.
    public let protocolVersion: Int
    /// The packet types this device accepts.
    public let incomingCapabilities: Set<String>
    /// The packet types this device sends.
    public let outgoingCapabilities: Set<String>

    public init(
        id: String,
        name: String,
        type: DeviceType = .desktop,
        protocolVersion: Int = NetworkPacket.protocolVersion,
        incomingCapabilities: Set<String> = NetworkPacket.incomingCapabilities,
        outgoingCapabilities: Set<String> = NetworkPacket.outgoingCapabilities
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.protocolVersion = protocolVersion
        self.incomingCapabilities = incomingCapabilities
        self.outgoingCapabilities = outgoingCapabilities
    }

    /// The identity packet sent in the clear, before TLS starts.
    ///
    /// It carries the TCP port so the phone knows where to reach us.
    public func discoveryPacket(tcpPort: Int) -> NetworkPacket {
        NetworkPacket(
            type: .identity,
            body: [
                "deviceId": .string(id),
                "deviceName": .string(name),
                "protocolVersion": .number(Double(protocolVersion)),
                "tcpPort": .number(Double(tcpPort)),
            ]
        )
    }

    /// The identity packet sent inside the encrypted channel.
    public func secureIdentityPacket() -> NetworkPacket {
        NetworkPacket(
            type: .identity,
            body: [
                "deviceId": .string(id),
                "deviceName": .string(name),
                "deviceType": .string(type.rawValue),
                "protocolVersion": .number(Double(protocolVersion)),
                "incomingCapabilities": .array(incomingCapabilities.sorted().map { .string($0) }),
                "outgoingCapabilities": .array(outgoingCapabilities.sorted().map { .string($0) }),
            ]
        )
    }

    /// The identity packet sent to one specific peer over TCP.
    public func connectionPacket(targetDeviceId: String, targetProtocolVersion: Int) -> NetworkPacket {
        NetworkPacket(
            type: .identity,
            body: [
                "deviceId": .string(id),
                "deviceName": .string(name),
                "protocolVersion": .number(Double(protocolVersion)),
                "targetDeviceId": .string(targetDeviceId),
                "targetProtocolVersion": .number(Double(targetProtocolVersion)),
            ]
        )
    }

    /// Reads an identity from an identity packet.
    public init?(packet: NetworkPacket) {
        guard packet.type == NetworkPacket.PacketType.identity.rawValue,
              let id = packet.string("deviceId"),
              let name = packet.string("deviceName"),
              !name.isEmpty
        else { return nil }
        self.id = id
        self.name = name
        type = packet.string("deviceType").flatMap(DeviceType.init(rawValue:)) ?? .desktop
        protocolVersion = packet.int("protocolVersion") ?? 0
        incomingCapabilities = Set(packet.strings("incomingCapabilities") ?? [])
        outgoingCapabilities = Set(packet.strings("outgoingCapabilities") ?? [])
    }
}

/// The rules for a valid device id.
public enum DeviceId {
    /// The pattern the phone enforces on an identity packet.
    public static let pattern = "^[a-zA-Z0-9_-]{32,38}$"

    /// True when the id passes the phone's check.
    public static func isValid(_ id: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(id.startIndex..., in: id)
        return regex.firstMatch(in: id, range: range) != nil
    }

    /// A fresh device id that passes the phone's check.
    ///
    /// It uses only letters and digits, so it is also a safe file name and a
    /// safe mDNS instance name.
    public static func generate() -> String {
        var id = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        // A UUID without dashes is 32 characters, which is the shortest the
        // phone accepts. Add a little more entropy in case a future phone
        // wants more.
        while id.count < 38 {
            id += UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)
        }
        return String(id.prefix(38))
    }
}

/// The name this Mac shows on the phone.
///
/// The name travels in the clear with every announcement, so it is worth
/// keeping it short, plain and free of anything that says who owns the
/// machine. The KDE Connect apps clean a name up in the same way: the
/// characters that would be awkward in a file name or in a notification are
/// taken out, and the name is cut to thirty-two characters.
public enum AnnouncedName {
    /// The characters the KDE Connect apps leave out of a device name.
    private static let forbidden = CharacterSet(charactersIn: "\"',;:.!?()[]<>")

    /// The longest name the phone shows.
    public static let maximumLength = 32

    /// A name that is safe to announce.
    ///
    /// - Parameter name: The name the user chose, or the name of the Mac.
    /// - Returns: The name without the characters the phone does not take,
    ///   cut to the length the phone shows.
    public static func sanitize(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let kept = trimmed.unicodeScalars.filter { forbidden.contains($0) == false }
        let text = String(String.UnicodeScalarView(kept))
        return String(text.prefix(maximumLength))
    }

    /// The name of this Mac, as the phone should see it.
    ///
    /// The local host name is used, not the friendly name. The friendly name
    /// on a Mac often carries the name of the person who owns it, and this
    /// name is announced to everyone on the network in the clear.
    ///
    /// The short host name is used, without the domain, because the phone
    /// shows the name on one line and the domain only adds noise.
    ///
    /// The name is taken the way the Mac shows it, so a Mac called "tiMac"
    /// announces itself as "tiMac". The domain name is all lower case, and
    /// that is the name the system hands out first.
    public static func defaultName() -> String {
        defaultName(localized: Host.current().localizedName, host: Host.current().name)
    }

    /// The name of this Mac, from the names the system gives.
    ///
    /// The localized name is the name the Mac shows for itself, with the case
    /// it shows it in. The host name is the fallback: it carries the domain,
    /// and it is all lower case.
    ///
    /// - Parameters:
    ///   - localized: The name the Mac shows for itself.
    ///   - host: The name the system gives for the Mac, with the domain.
    /// - Returns: The name without the domain, with the case the Mac shows.
    static func defaultName(localized: String?, host: String?) -> String {
        let raw = [localized, host]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.isEmpty == false } ?? "Mac"
        let short = raw.split(separator: ".").first.map(String.init) ?? raw
        return sanitize(short)
    }
}
