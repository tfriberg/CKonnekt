/// Tells a plain address from a name.
///
/// A phone is found in two ways. The broadcast it sends carries the address
/// it came from, and the record it announces on the network carries a name.
/// A name can stand for several addresses, and looking it up costs the
/// network seconds. A plain address is where the phone is, so it is worth
/// more than a name.
enum PlainAddress {
    /// The host as a plain address, when it is one.
    ///
    /// The prefix an IPv4 address carries in an IPv6 socket is taken off, so
    /// the two ways of writing the same address are one address.
    static func address(of host: String?) -> String? {
        guard let host, host.isEmpty == false else { return nil }
        let bare = host.hasPrefix("::ffff:") ? String(host.dropFirst("::ffff:".count)) : host
        if bare.contains(":") { return bare }
        let labels = bare.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 4,
              labels.allSatisfy({ $0.isEmpty == false && $0.allSatisfy(\.isNumber) })
        else { return nil }
        return bare
    }

    /// True when two hosts can be the same place.
    ///
    /// The connection in use and the address a phone was heard at are
    /// written in different ways: one by the socket, the other by the
    /// broadcast. A phone with an IPv4 address and a link-local IPv6
    /// address is one phone on two interfaces, and its connections are not
    /// two phones.
    ///
    /// When the two cannot be compared, they are taken to be the same
    /// place. A connection that is good is not given up on a guess.
    static func isSamePlace(_ first: String?, _ second: String?) -> Bool {
        guard let first, let second else { return true }
        guard let firstAddress = address(of: first),
              let secondAddress = address(of: second)
        else { return true }
        if firstAddress == secondAddress { return true }
        // One address on one interface and the other on another: the same
        // phone on two interfaces.
        if isLinkLocalIPv6(firstAddress) != isLinkLocalIPv6(secondAddress) { return true }
        // Two families are two ways of reaching the same network. A phone
        // that answers on both is one phone, and the connection that works
        // is not given up for the other one.
        if isIPv4(firstAddress) != isIPv4(secondAddress) { return true }
        return false
    }

    /// True when two hosts are the same address, written in two ways.
    ///
    /// This is stricter than `isSamePlace`: there a phone that answers on
    /// two families is one phone, while here the address itself has to
    /// match. The call rule heals a link only from a sighting at the very
    /// address the link is on, so a sighting on the other family never
    /// gives the working connection up.
    static func isSameAddress(_ first: String?, _ second: String?) -> Bool {
        guard let firstAddress = address(of: first),
              let secondAddress = address(of: second)
        else { return false }
        return firstAddress == secondAddress
    }

    /// True when the address is an IPv4 address.
    static func isIPv4(_ address: String) -> Bool {
        address.contains(":") == false
    }

    /// True when the address only works on one interface.
    ///
    /// A phone with both an IPv4 address and a link-local IPv6 address
    /// announces itself from both. The link-local one is not the phone
    /// moving: it is the same phone on another interface.
    static func isLinkLocalIPv6(_ address: String) -> Bool {
        let bare = address.lowercased()
        guard bare.contains(":") else { return false }
        // The first group holds the first sixteen bits. The link-local
        // range is fe80::/10, so the first ten bits are what matter.
        let first = bare.split(separator: ":", omittingEmptySubsequences: false).first ?? ""
        guard first.isEmpty == false, first.count <= 4, let value = UInt16(first, radix: 16)
        else { return false }
        return (value & 0xffc0) == 0xfe80
    }
}
