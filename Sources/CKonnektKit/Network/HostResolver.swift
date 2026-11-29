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
///
/// A lookup can wait for the network for seconds. A name that the network
/// does not know waits the longest, and the answer is kept for a moment, so
/// a burst of tries costs one lookup instead of one per try.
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
        resolve(host).addresses
    }

    /// What a name lookup found.
    public enum Answer: Sendable, Equatable {
        /// The addresses the name stands for, in the order they should be tried.
        case addresses([Candidate])
        /// The network does not know the name.
        case unknown
        /// The name is known, but none of its addresses can be used.
        case unusable

        /// The addresses to try, in order.
        public var addresses: [Candidate] {
            if case .addresses(let found) = self { return found }
            return []
        }

        /// True when the network does not know the name at all.
        ///
        /// This is the answer that takes the longest to get, because the
        /// network is asked and waits before it gives up.
        public var isUnknown: Bool { self == .unknown }
    }

    /// How long the answer for a name that was found is kept.
    ///
    /// The address of a phone on the network changes rarely, and asking the
    /// network again for a name it already answered costs seconds when the
    /// name is not there.
    public static let foundLifetime: TimeInterval = 60

    /// How long the answer for a name that was not found is kept.
    ///
    /// A name that cannot be resolved waits for the network to give up, and
    /// that wait is five seconds. A phone that comes back is found again
    /// after this wait, and a burst of tries costs one lookup.
    public static let missingLifetime: TimeInterval = 10

    /// The answers that were given, and when they were given.
    private static let cache = AnswerCache()

    /// Looks a name up and keeps the answer for a while.
    ///
    /// The answer is kept so a burst of tries does not ask the network once
    /// per try. A name that was found is kept for a minute, and a name that
    /// was not found for a few seconds, so a phone that comes back is found
    /// again soon.
    public static func resolve(_ host: String) -> Answer {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return .unknown }

        let now = Date()
        if let remembered = cache.answer(for: trimmed) {
            let age = now.timeIntervalSince(remembered.at)
            let lifetime = remembered.answer.isUnknown ? missingLifetime : foundLifetime
            if age < lifetime { return remembered.answer }
        }

        let answer = lookUp(trimmed)
        cache.remember(answer, for: trimmed, at: now)
        cache.countLookup(for: trimmed)
        return answer
    }

    /// Forgets every answer that was kept.
    ///
    /// A test that changes the network wants to ask the network again, and
    /// not the answer from before the change.
    static func clearCache() {
        cache.removeAll()
    }

    /// Forgets the answer for one name.
    static func clearCache(for host: String) {
        cache.removeAll(for: host)
    }

    /// How many times the network was asked about one name.
    ///
    /// The tests use this to prove that a name is asked about once and not
    /// once per try.
    static func lookupCount(for host: String) -> Int {
        cache.lookupCount(for: host)
    }

    /// Asks the network about a name.
    private static func lookUp(_ host: String) -> Answer {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_flags = 0

        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else { return .unknown }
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

        guard found.isEmpty == false else { return .unusable }

        // The best address first: IPv4, then a global IPv6 address, then a
        // link-local IPv6 address.
        return .addresses(found.sorted { rank($0) < rank($1) })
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

/// The answers that were given, and when they were given.
///
/// The answers are shared by every caller, because a name is worth asking
/// about once. The lock keeps the answers safe, and the answers are only a
/// short list.
private final class AnswerCache: @unchecked Sendable {
    /// One answer, and the moment it was given.
    struct Entry {
        var answer: HostResolver.Answer
        var at: Date
    }

    /// How many answers are kept at most.
    ///
    /// The list is small. The oldest answers are dropped when it grows past
    /// this many entries.
    private static let limit = 64

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var lookups: [String: Int] = [:]

    /// The answer that was given for a name, if there is one.
    func answer(for host: String) -> Entry? {
        lock.withLock { entries[host] }
    }

    /// Counts one question that was asked of the network.
    func countLookup(for host: String) {
        lock.withLock { lookups[host, default: 0] += 1 }
    }

    /// How many times the network was asked about a name.
    func lookupCount(for host: String) -> Int {
        lock.withLock { lookups[host] ?? 0 }
    }

    /// Keeps the answer for a name.
    func remember(_ answer: HostResolver.Answer, for host: String, at: Date) {
        lock.withLock {
            entries[host] = Entry(answer: answer, at: at)
            if entries.count > Self.limit {
                let old = entries
                    .sorted { $0.value.at < $1.value.at }
                    .prefix(entries.count - Self.limit)
                for entry in old { entries.removeValue(forKey: entry.key) }
            }
        }
    }

    /// Forgets every answer.
    func removeAll() {
        lock.withLock { entries.removeAll() }
    }

    /// Forgets the answer for one name.
    func removeAll(for host: String) {
        lock.withLock { _ = entries.removeValue(forKey: host) }
    }
}
