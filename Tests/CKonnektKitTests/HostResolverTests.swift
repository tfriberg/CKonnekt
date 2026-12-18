import Foundation
import Testing

@testable import CKonnektKit

@Suite("Host resolver")
struct HostResolverTests {
    /// The IPv4 address of a phone is the one that works from anywhere on
    /// the network. A link-local IPv6 address only works on the interface
    /// it came from, so it goes last.
    @Test("IPv4 comes before link-local IPv6")
    func ipv4ComesFirst() {
        let candidates = HostResolver.resolve("localhost").addresses
        #expect(candidates.isEmpty == false)

        let ipv4 = candidates.firstIndex { $0.isIPv4 }
        let linkLocal = candidates.firstIndex { $0.isLinkLocal }
        if let ipv4, let linkLocal {
            #expect(ipv4 < linkLocal)
        }
    }

    /// A name that cannot be resolved gives nothing to try.
    @Test("A name that does not resolve gives no addresses")
    func unknownNameGivesNothing() {
        #expect(HostResolver.resolve("no-such-host.invalid").addresses.isEmpty)
        #expect(HostResolver.resolve("").addresses.isEmpty)
    }

    /// The network is asked about a name once, and the answer is kept.
    ///
    /// A name the network does not know takes five seconds to say so. A
    /// burst of tries that asked every time would hold the app up for the
    /// whole burst.
    @Test("A name is asked about once and the answer is kept")
    func keepsTheAnswer() {
        let host = "no-such-host-keeps-the-answer.invalid"
        HostResolver.clearCache(for: host)

        let first = HostResolver.resolve(host)
        let second = HostResolver.resolve(host)

        #expect(first == .unknown)
        #expect(second == .unknown)
        #expect(first.isUnknown)
        #expect(HostResolver.lookupCount(for: host) == 1)
    }

    /// A test that changes the network wants to ask it again.
    @Test("Forgetting the answers asks the network again")
    func forgetsTheAnswers() {
        let host = "no-such-host-forgets-the-answer.invalid"
        HostResolver.clearCache(for: host)

        _ = HostResolver.resolve(host)
        HostResolver.clearCache(for: host)
        _ = HostResolver.resolve(host)

        #expect(HostResolver.lookupCount(for: host) == 2)
    }

    /// A name the network knows gives the addresses to try.
    @Test("A name the network knows gives its addresses")
    func knownNameGivesItsAddresses() {
        HostResolver.clearCache(for: "localhost")
        let answer = HostResolver.resolve("localhost")
        #expect(answer.addresses.isEmpty == false)
        #expect(answer.isUnknown == false)
    }

    /// An address that is already written out resolves to itself.
    @Test("A literal address resolves to itself")
    func literalAddressResolvesToItself() {
        let candidates = HostResolver.resolve("192.0.2.7").addresses
        #expect(candidates.count == 1)
        #expect(candidates.first?.address == "192.0.2.7")
        #expect(candidates.first?.isIPv4 == true)
    }

    /// A link-local IPv6 address needs the interface it belongs to. Without
    /// the interface name after it, the socket cannot send anything.
    @Test("A link-local IPv6 address carries the interface")
    func linkLocalCarriesTheInterface() {
        // The loopback interface has a link-local address on every Mac.
        guard let interface = linkLocalInterface() else { return }
        let candidates = HostResolver.resolve(interface.address).addresses
        guard let candidate = candidates.first(where: { $0.isLinkLocal }) else { return }
        #expect(candidate.address.contains("%" + interface.name))
    }

    /// Finds an interface on this Mac that has a link-local IPv6 address.
    private func linkLocalInterface() -> (name: String, address: String)? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let info = cursor {
            let entry = info.pointee
            if entry.ifa_addr.pointee.sa_family == UInt8(AF_INET6) {
                let address = entry.ifa_addr.withMemoryRebound(
                    to: sockaddr_in6.self,
                    capacity: 1
                ) { $0.pointee }
                let bytes = withUnsafeBytes(of: address.sin6_addr) { Array($0) }
                if bytes.count >= 2, bytes[0] == 0xfe, (bytes[1] & 0xc0) == 0x80 {
                    let name = String(cString: entry.ifa_name)
                    var value = address
                    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                    inet_ntop(
                        AF_INET6,
                        &value.sin6_addr,
                        &buffer,
                        socklen_t(INET6_ADDRSTRLEN)
                    )
                    let bytes = buffer.map { UInt8(bitPattern: $0) }
                    let end = bytes.firstIndex(of: 0) ?? bytes.endIndex
                    return (name, String(decoding: bytes[..<end], as: UTF8.self))
                }
            }
            cursor = entry.ifa_next
        }
        return nil
    }
}
