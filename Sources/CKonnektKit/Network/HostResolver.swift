import Foundation

/// Finds the addresses of a phone on the network.
///
/// The phone is found by name, and a name can answer with more than one
/// address. Two of those cases matter here.
///
/// A link-local IPv6 address belongs to one interface, and a connect to it
/// fails without that interface. The address gets the interface name
/// written after it, so the socket knows where to send the packets.
///
/// The order of the addresses matters too. A phone on a home network often
/// answers with both an IPv4 address and a link-local IPv6 address. The
/// IPv4 one is the one that works from anywhere on the network, so it goes
/// first. The link-local one goes last, because it only works on the
/// interface it came from.
public enum HostResolver {
    /// One address to try.
    public struct Candidate: Sendable, Equatable {
        /// The address as it goes into a socket.
        ///
        /// A link-local IPv6 address carries the interface name after a
        /// percent sign.
        public let address: String
        /// True when the address only works on one interface.
        public let isLinkLocal: Bool
        /// True when the address is IPv4.
        public let isIPv4: Bool
    }

    /// The addresses of a host, in the order they should be tried.
    ///
    /// The list is empty when the host cannot be resolved. A host that is
    /// already an address resolves to itself.
    public static func candidates(for host: String) -> [Candidate] {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_flags = 0

        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(trimmed, nil, &hints, &result)
        guard status == 0, let first = result else { return [] }
        defer { freeaddrinfo(first) }

        var found: [Candidate] = []
        var seen = Set<String>()
        var cursor: UnsafeMutablePointer<addrinfo>? = first

        while let info = cursor {
            if let address = info.pointee.ai_addr {
                if let candidate = candidate(from: address, family: info.pointee.ai_family),
                   seen.insert(candidate.address).inserted
                {
                    found.append(candidate)
                }
            }
            cursor = info.pointee.ai_next
        }

        // The best address first: IPv4, then a global IPv6 address, then a
        // link-local IPv6 address.
        return found.sorted { rank($0) < rank($1) }
    }

    /// Puts an address in the order it should be tried.
    private static func rank(_ candidate: Candidate) -> Int {
        if candidate.isIPv4 { return 0 }
        if candidate.isLinkLocal { return 2 }
        return 1
    }

    /// Reads one address out of a socket address.
    private static func candidate(from address: UnsafePointer<sockaddr>, family: Int32) -> Candidate? {
        switch family {
        case AF_INET:
            var value = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &value.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
                return nil
            }
            return Candidate(
                address: text(buffer),
                isLinkLocal: false,
                isIPv4: true
            )
        case AF_INET6:
            var value = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            guard inet_ntop(AF_INET6, &value.sin6_addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
                return nil
            }
            var address = text(buffer)

            // The first two bytes of a link-local address are fe80.
            let bytes = withUnsafeBytes(of: value.sin6_addr) { Array($0) }
            let isLinkLocal = bytes.count >= 2
                && bytes[0] == 0xfe
                && (bytes[1] & 0xc0) == 0x80

            // A link-local address belongs to one interface. The scope says
            // which one, and the socket needs the name of it. The scope
            // that comes with the address is used when there is one. When
            // there is not, the interface is found by the prefix, because
            // the answer for a name on the network often has no scope.
            if isLinkLocal {
                let scope = value.sin6_scope_id
                let name = scope != 0
                    ? interfaceName(for: scope)
                    : interfaceName(forLinkLocalPrefix: bytes)
                if let name {
                    address += "%" + name
                }
            }

            return Candidate(
                address: address,
                isLinkLocal: isLinkLocal,
                isIPv4: false
            )
        default:
            return nil
        }
    }

    /// The name of the interface with this number.
    private static func interfaceName(for scope: UInt32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        guard if_indextoname(scope, &buffer) != nil else { return nil }
        let name = text(buffer)
        return name.isEmpty ? nil : name
    }

    /// The name of the interface that holds a link-local address with the
    /// same prefix.
    ///
    /// A link-local address works on one interface only, and the prefix
    /// says which one. The first half of the address is the prefix that
    /// every link-local address on an interface shares.
    private static func interfaceName(forLinkLocalPrefix bytes: [UInt8]) -> String? {
        guard bytes.count >= 8 else { return nil }

        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let info = cursor {
            let entry = info.pointee
            if entry.ifa_addr.pointee.sa_family == UInt8(AF_INET6) {
                let value = entry.ifa_addr.withMemoryRebound(
                    to: sockaddr_in6.self,
                    capacity: 1
                ) { $0.pointee }
                let own = withUnsafeBytes(of: value.sin6_addr) { Array($0) }
                let isLinkLocal = own.count >= 2
                    && own[0] == 0xfe
                    && (own[1] & 0xc0) == 0x80
                if isLinkLocal, own.count >= 8, Array(own[0..<8]) == Array(bytes[0..<8]) {
                    let name = text(interfaceNameBytes(entry.ifa_name))
                    if !name.isEmpty { return name }
                }
            }
            cursor = entry.ifa_next
        }
        return nil
    }

    /// The bytes of an interface name.
    private static func interfaceNameBytes(_ name: UnsafePointer<CChar>) -> [CChar] {
        var bytes: [CChar] = []
        var index = 0
        while name[index] != 0, index < Int(IFNAMSIZ) {
            bytes.append(name[index])
            index += 1
        }
        bytes.append(0)
        return bytes
    }

    /// Reads a C string out of a buffer.
    private static func text(_ buffer: [CChar]) -> String {
        let bytes = buffer.map { UInt8(bitPattern: $0) }
        let end = bytes.firstIndex(of: 0) ?? bytes.endIndex
        return String(decoding: bytes[..<end], as: UTF8.self)
    }
}
