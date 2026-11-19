import Foundation
import Testing

@testable import OsxConnectKit

@Suite("Device sighting")
struct DeviceSightingTests {
    private func device(host: String, port: UInt16 = 1716) -> DiscoveredDevice {
        DiscoveredDevice(
            id: "ckonnektsamplephone000000000001",
            name: "Sample Phone",
            type: "phone",
            protocolVersion: 8,
            host: host,
            port: port
        )
    }

    /// A device that was not known before is new.
    @Test("A device that was not known before is new")
    func aNewDevice() {
        #expect(
            DeviceSighting.change(previous: nil, current: device(host: "192.0.2.102"))
                == .new
        )
    }

    /// The address of a phone can arrive after its identity, because the
    /// record that holds the address sometimes goes stale.
    @Test("An address that arrives after the identity is a change")
    func anAddressThatArrivesLate() {
        let withoutAddress = device(host: "")
        let withAddress = device(host: "192.0.2.102")
        #expect(
            DeviceSighting.change(previous: withoutAddress, current: withAddress)
                == .addressChanged
        )
    }

    /// A phone that got a new lease from the router has a new address.
    @Test("A new address for a known device is a change")
    func aNewAddress() {
        #expect(
            DeviceSighting.change(
                previous: device(host: "192.0.2.138"),
                current: device(host: "192.0.2.102")
            ) == .addressChanged
        )
    }

    /// The same sighting twice is not a change, so the app does not keep
    /// connecting to the same phone over and over.
    @Test("The same sighting twice is not a change")
    func theSameSighting() {
        #expect(
            DeviceSighting.change(
                previous: device(host: "192.0.2.102"),
                current: device(host: "192.0.2.102")
            ) == .unchanged
        )
    }

    /// The port is part of the address. A phone that listens on another
    /// port is somewhere else.
    @Test("A new port is a change")
    func aNewPort() {
        #expect(
            DeviceSighting.change(
                previous: device(host: "192.0.2.102", port: 1716),
                current: device(host: "192.0.2.102", port: 1717)
            ) == .addressChanged
        )
    }
}
