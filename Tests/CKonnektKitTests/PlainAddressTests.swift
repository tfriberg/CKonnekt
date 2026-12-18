import Foundation
import Testing

@testable import CKonnektKit

@Suite("Plain address")
struct PlainAddressTests {
    /// An IPv4 address is an address.
    @Test("An IPv4 address is an address")
    func anIPv4Address() {
        #expect(PlainAddress.address(of: "192.0.2.102") == "192.0.2.102")
    }

    /// A name is not an address.
    ///
    /// A name can stand for several addresses, and looking it up costs the
    /// network seconds.
    @Test("A name is not an address")
    func aName() {
        #expect(PlainAddress.address(of: "Android_64KPM57W.local") == nil)
        #expect(PlainAddress.address(of: "phone.example.com") == nil)
        #expect(PlainAddress.address(of: "") == nil)
        #expect(PlainAddress.address(of: nil) == nil)
    }

    /// An IPv6 address is an address.
    @Test("An IPv6 address is an address")
    func anIPv6Address() {
        #expect(PlainAddress.address(of: "2001:db8::1") == "2001:db8::1")
    }

    /// An IPv4 address in an IPv6 socket carries a prefix. The two ways of
    /// writing the same address are one address.
    @Test("The prefix of an IPv4 address in an IPv6 socket is taken off")
    func theIPv4Prefix() {
        #expect(PlainAddress.address(of: "::ffff:192.0.2.102") == "192.0.2.102")
    }

    /// A link-local address only works on one interface.
    ///
    /// A phone with both an IPv4 address and a link-local IPv6 address
    /// announces itself from both. The link-local one is not the phone
    /// moving: it is the same phone on another interface.
    @Test("A link-local address is told apart from a global one")
    func linkLocalAddresses() {
        #expect(PlainAddress.isLinkLocalIPv6("fe80::1%en0") == true)
        #expect(PlainAddress.isLinkLocalIPv6("feb0::1") == true)
        #expect(PlainAddress.isLinkLocalIPv6("2001:db8::1") == false)
        #expect(PlainAddress.isLinkLocalIPv6("192.0.2.102") == false)
    }

    /// The address in the socket carries a prefix, so the two ways of
    /// writing the same address are one address.
    @Test("Two ways of writing one address are one place")
    func theSamePlace() {
        #expect(
            PlainAddress.isSamePlace("::ffff:192.0.2.102", "192.0.2.102") == true
        )
        #expect(
            PlainAddress.isSamePlace("192.0.2.102", "192.0.2.137") == false
        )
    }

    /// A phone with an IPv4 address and a link-local IPv6 address is one
    /// phone on two interfaces.
    @Test("A link-local address and an IPv4 address can be one phone")
    func onePhoneOnTwoInterfaces() {
        #expect(
            PlainAddress.isSamePlace("fe80::1%en0", "192.0.2.102") == true
        )
    }

    /// A name cannot be compared with an address, so the two are taken to
    /// be the same place. A connection that is good is not given up on a
    /// guess.
    @Test("A name and an address are taken to be the same place")
    func aNameCannotBeCompared() {
        #expect(
            PlainAddress.isSamePlace("Android_64KPM57W.local", "192.0.2.102") == true
        )
        #expect(PlainAddress.isSamePlace(nil, "192.0.2.102") == true)
    }

    /// A phone that answers on both an IPv4 address and an IPv6 address is
    /// one phone. The connection that works is not given up for the other
    /// one.
    @Test("Two families are one phone")
    func twoFamiliesAreOnePhone() {
        #expect(
            PlainAddress.isSamePlace("2001:db8::1", "192.0.2.102") == true
        )
        #expect(
            PlainAddress.isSamePlace("2001:db8::1", "2001:db8::2") == false
        )
    }
}
