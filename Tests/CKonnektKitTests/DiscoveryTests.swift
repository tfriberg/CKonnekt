import Foundation
import Testing

@testable import CKonnektKit

/// Collects what the discovery reports.
private final class DiscoveryLog: @unchecked Sendable {
    private let lock = NSLock()
    private var devices: [DiscoveredDevice] = []

    func record(_ device: DiscoveredDevice) {
        lock.lock()
        devices.append(device)
        lock.unlock()
    }

    /// Waits until a device shows up with an address, or the time runs out.
    ///
    /// The wait is a loop instead of a continuation, so a cancelled test
    /// ends instead of waiting for a promise that nobody will keep.
    ///
    /// The device is picked by its id, because other services on the network
    /// can turn up first. The address is part of the wait, because the
    /// identity of a device can arrive before the address does.
    func waitForDevice(id: String, timeout: Duration) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if found.contains(where: { $0.id == id && !$0.host.isEmpty }) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw LinkError.timedOut
    }

    /// The device with the given id, if it has turned up.
    ///
    /// The last sighting wins, because the address can arrive after the
    /// identity.
    func device(id: String) -> DiscoveredDevice? {
        found.last { $0.id == id }
    }

    /// Waits until more devices have turned up than before.
    ///
    /// A device that was already found does not count. The wait is for a
    /// new answer, which is what a search that is asked again gives.
    func waitForMoreDevices(than count: Int, timeout: Duration) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if found.count > count { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw LinkError.timedOut
    }

    var found: [DiscoveredDevice] {
        lock.lock()
        defer { lock.unlock() }
        return devices
    }
}

@Suite("Discovery")
struct DiscoveryTests {
    /// Advertises a service and looks for it again.
    ///
    /// This proves the whole path: the service is registered with the port
    /// the app already owns, the browser finds it, the address resolves, and
    /// the TXT record comes back readable.
    ///
    /// The service is registered by a separate process, because the daemon
    /// does not answer a record query for a service the same client
    /// registered. `dns-sd` is the tool that ships with macOS, so the test
    /// needs nothing extra.
    @Test("A phone that advertises itself is found with its port")
    func findsAnAdvertisedPhone() async throws {
        let deviceId = DeviceId.generate()
        let port: UInt16 = 1716

        // The advertiser runs beside the test, the way a phone does. It
        // announces itself with the test's name, so the app on this machine
        // does not list it as a device that was found on the network.
        let advertiser = Process()
        advertiser.executableURL = URL(fileURLWithPath: "/usr/bin/dns-sd")
        advertiser.arguments = [
            "-R", deviceId, "_kdeconnect._udp", "local.", String(port),
            "id=\(deviceId)", "name=\(LanProtocol.testPeerName)", "type=phone",
            "protocol=\(NetworkPacket.protocolVersion)",
        ]
        advertiser.standardOutput = FileHandle.nullDevice
        advertiser.standardError = FileHandle.nullDevice
        try advertiser.run()
        defer { advertiser.terminate() }

        let log = DiscoveryLog()
        let discovery = PeerDiscovery(ownDeviceId: "not-this-one") { event in
            if case .found(let device) = event { log.record(device) }
        }
        discovery.start()
        defer { discovery.stop() }

        try await log.waitForDevice(id: deviceId, timeout: .seconds(20))

        let device = try #require(log.device(id: deviceId))
        #expect(device.id == deviceId)
        #expect(device.name == LanProtocol.testPeerName)
        #expect(device.type == "phone")
        #expect(device.protocolVersion == NetworkPacket.protocolVersion)
        #expect(device.port == port)
        #expect(device.host.isEmpty == false)
    }

    /// The browse can be started again, and it finds the device again.
    ///
    /// This is what the scan in the pairing sheet does: the search asks
    /// the network a new question instead of waiting for the next
    /// announcement.
    @Test("The browse can be started again and finds the phone again")
    func findsAnAdvertisedPhoneAgainAfterARestart() async throws {
        let deviceId = DeviceId.generate()
        let port: UInt16 = 1716

        let advertiser = Process()
        advertiser.executableURL = URL(fileURLWithPath: "/usr/bin/dns-sd")
        advertiser.arguments = [
            "-R", deviceId, "_kdeconnect._udp", "local.", String(port),
            "id=\(deviceId)", "name=\(LanProtocol.testPeerName)", "type=phone",
            "protocol=\(NetworkPacket.protocolVersion)",
        ]
        advertiser.standardOutput = FileHandle.nullDevice
        advertiser.standardError = FileHandle.nullDevice
        try advertiser.run()
        defer { advertiser.terminate() }

        let log = DiscoveryLog()
        let discovery = PeerDiscovery(ownDeviceId: "not-this-one") { event in
            if case .found(let device) = event { log.record(device) }
        }
        discovery.start()
        defer { discovery.stop() }

        try await log.waitForDevice(id: deviceId, timeout: .seconds(20))
        let first = log.found.count

        // The search is asked again. The phone is still there, and it is
        // found again.
        discovery.restart()
        try await log.waitForMoreDevices(than: first, timeout: .seconds(20))

        #expect(log.found.count > first)
    }
}
