import Foundation
import Testing

@testable import OsxConnectKit

/// Collects what the discovery reports.
private final class DiscoveryLog: @unchecked Sendable {
    private let lock = NSLock()
    private var devices: [PeerDiscovery.DiscoveredDevice] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func record(_ device: PeerDiscovery.DiscoveredDevice) {
        lock.lock()
        devices.append(device)
        let toResume = waiters
        waiters = []
        lock.unlock()
        for waiter in toResume { waiter.resume() }
    }

    func waitForDevice() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if !devices.isEmpty {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    var found: [PeerDiscovery.DiscoveredDevice] {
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
    @Test("A phone that advertises itself is found with its port")
    func findsAnAdvertisedPhone() async throws {
        let deviceId = DeviceId.generate()
        let port: UInt16 = 1716

        let log = DiscoveryLog()
        let discovery = PeerDiscovery(ownDeviceId: "not-this-one") { event in
            if case .found(let device) = event { log.record(device) }
        }
        discovery.start()
        defer { discovery.stop() }

        let advertiser = BonjourAdvertiser { _ in }
        advertiser.start(
            name: deviceId,
            port: port,
            record: .init(
                id: deviceId,
                name: "Test Phone",
                type: "phone",
                protocolVersion: NetworkPacket.protocolVersion
            )
        )
        defer { advertiser.stop() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { await log.waitForDevice() }
            group.addTask {
                try await Task.sleep(for: .seconds(15))
                throw LinkError.timedOut
            }
            try await group.next()
            group.cancelAll()
        }

        let device = try #require(log.found.first)
        #expect(device.id == deviceId)
        #expect(device.name == "Test Phone")
        #expect(device.type == "phone")
        #expect(device.protocolVersion == NetworkPacket.protocolVersion)
        #expect(device.port == port)
        #expect(device.host.isEmpty == false)
    }
}
