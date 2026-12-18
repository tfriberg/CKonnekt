import Foundation
import NIOPosix
import Testing

@testable import CKonnektKit

/// Collects what the discovery reports.
private final class UdpLog: @unchecked Sendable {
    private let lock = NSLock()
    private var devices: [DiscoveredDevice] = []
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func record(_ device: DiscoveredDevice) {
        lock.lock()
        devices.append(device)
        let toResume = waiters
        waiters = []
        lock.unlock()
        for waiter in toResume { waiter.resume() }
    }

    /// Waits until at least one device turns up.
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

    var found: [DiscoveredDevice] {
        lock.lock()
        defer { lock.unlock() }
        return devices
    }
}

/// A flag the socket path reads, and the test flips.
///
/// The Mac asks whether it may announce, so the test changes the answer the
/// same way the app does: by being connected to a phone.
private final class ConnectionFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    var value: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
        set {
            lock.lock()
            stored = newValue
            lock.unlock()
        }
    }
}

@Suite("UDP discovery")
struct UdpDiscoveryTests {
    /// Waits for a device, but not forever.
    private func waitForDevice(_ log: UdpLog) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { await log.waitForDevice() }
            group.addTask {
                try await Task.sleep(for: .seconds(10))
                throw LinkError.timedOut
            }
            try await group.next()
            group.cancelAll()
        }
    }

    /// Waits for a number of devices, but not forever.
    private func waitForDevices(_ log: UdpLog, _ count: Int) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                while log.found.count < count {
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(10))
                throw LinkError.timedOut
            }
            try await group.next()
            group.cancelAll()
        }
    }

    /// A phone broadcasts its identity, and the Mac finds it.
    ///
    /// Both ends live on this machine, so the broadcast goes to the loopback
    /// address instead of the network.
    @Test("A phone that broadcasts its identity is found")
    func findsABroadcastPhone() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()
        let macIdentity = DeviceIdentity(id: macId, name: "Mac")
        let phoneIdentity = DeviceIdentity(id: phoneId, name: "Test Phone")

        // The Mac listens on a free port and sends its own broadcast there.
        let macLog = UdpLog()
        let mac = UdpDiscovery(
            ownDeviceId: macId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: nil,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { event in
            if case .found(let device) = event { macLog.record(device) }
        }
        let macPort = try await mac.start(identity: macIdentity, tcpPort: 1716)
        defer { mac.stop() }

        // The phone broadcasts to the port the Mac listens on.
        let phone = UdpDiscovery(
            ownDeviceId: phoneId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: macPort,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { _ in }
        try await phone.start(identity: phoneIdentity, tcpPort: 1717)
        defer { phone.stop() }

        try await waitForDevice(macLog)

        let device = try #require(macLog.found.first)
        #expect(device.id == phoneId)
        #expect(device.name == "Test Phone")
        #expect(device.protocolVersion == NetworkPacket.protocolVersion)
        #expect(device.port == 1717)
        #expect(device.host == "127.0.0.1")
    }

    /// The identity packet can be sent again.
    ///
    /// The scan in the pairing sheet sends it again, so a phone that did
    /// not answer the first time is asked again.
    @Test("The identity packet can be sent again")
    func broadcastsAgainOnRequest() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()
        let macIdentity = DeviceIdentity(id: macId, name: "Mac")
        let phoneIdentity = DeviceIdentity(id: phoneId, name: "Test Phone")

        // The phone listens and hears what the Mac sends.
        let phoneLog = UdpLog()
        let phone = UdpDiscovery(
            ownDeviceId: phoneId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: nil,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { event in
            if case .found(let device) = event { phoneLog.record(device) }
        }
        let phonePort = try await phone.start(identity: phoneIdentity, tcpPort: 1717)
        defer { phone.stop() }

        // The Mac sends its identity to the port the phone listens on.
        let mac = UdpDiscovery(
            ownDeviceId: macId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: phonePort,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { _ in }
        try await mac.start(identity: macIdentity, tcpPort: 1716)
        defer { mac.stop() }

        try await waitForDevice(phoneLog)
        #expect(phoneLog.found.first?.id == macId)

        // The duplicate window has to pass, or the phone takes the second
        // packet for a repeat of the first.
        try await Task.sleep(for: .seconds(2))
        mac.broadcastNow()
        try await waitForDevices(phoneLog, 2)
        #expect(phoneLog.found.count >= 2)
    }

    /// The Mac announces itself while no phone is connected, and stays quiet
    /// once one is.
    ///
    /// A phone that starts later has to find the Mac, and the announcement
    /// is how it does that on a network where multicast does not get through.
    /// Once a phone is connected the announcement stops: it makes the phone
    /// open a second connection, and the second connection replaces the
    /// first. The reference clients only announce themselves when they start
    /// and when the network changes, so a phone never hears an announcement
    /// it did not ask for.
    ///
    /// This is one test and one set of sockets because the two facts are the
    /// same rule, and the second is only a change of the answer. The rule
    /// itself is checked without a socket in `AnnounceRuleTests`; what this
    /// proves is that the socket path asks the rule.
    @Test("The identity is announced while no phone is connected, and not while one is")
    func announcesUntilAPhoneIsConnected() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()

        let phoneLog = UdpLog()
        let phone = UdpDiscovery(
            ownDeviceId: phoneId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: nil,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { event in
            if case .found(let device) = event { phoneLog.record(device) }
        }
        let phonePort = try await phone.start(
            identity: DeviceIdentity(id: phoneId, name: "Test Phone"),
            tcpPort: 1717
        )
        defer { phone.stop() }

        let connected = ConnectionFlag()
        let mac = UdpDiscovery(
            ownDeviceId: macId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: phonePort,
                broadcastInterval: 1,
                acceptsLoopback: true
            ),
            eventLoopGroup: group,
            onEvent: { _ in },
            shouldBroadcast: { connected.value == false }
        )
        try await mac.start(identity: DeviceIdentity(id: macId, name: "Mac"), tcpPort: 1716)
        defer { mac.stop() }

        // No phone is connected, so the Mac keeps announcing.
        try await waitForDevices(phoneLog, 2)
        #expect(phoneLog.found.count >= 2)

        // A phone is connected now. One more announcement may already be on
        // its way; after that the Mac must be quiet, even though the timer
        // keeps firing.
        connected.value = true
        // One tick may already be on its way when the answer changes.
        try await Task.sleep(for: .seconds(1))
        let heardWhileConnected = phoneLog.found.count
        // Two more ticks of the one second timer: enough for a repeat to
        // arrive if the rule were not being asked.
        try await Task.sleep(for: .seconds(2.5))
        #expect(phoneLog.found.count == heardWhileConnected)
    }

    /// The Mac hears its own broadcast and ignores it.
    @Test("Our own broadcast is ignored")
    func ignoresItsOwnBroadcast() async throws {        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let macIdentity = DeviceIdentity(id: macId, name: "Mac")

        let macLog = UdpLog()
        let mac = UdpDiscovery(
            ownDeviceId: macId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: nil,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { event in
            if case .found(let device) = event { macLog.record(device) }
        }
        try await mac.start(identity: macIdentity, tcpPort: 1716)
        defer { mac.stop() }

        // Give the broadcast time to come back around.
        try await Task.sleep(for: .seconds(1))

        #expect(macLog.found.isEmpty)
    }

    /// A packet with a TCP port outside the reserved range is refused.
    @Test("A packet with a port outside the range is refused")
    func refusesAPortOutsideTheRange() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()

        let macLog = UdpLog()
        let mac = UdpDiscovery(
            ownDeviceId: macId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: nil,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { event in
            if case .found(let device) = event { macLog.record(device) }
        }
        let macPort = try await mac.start(
            identity: DeviceIdentity(id: macId, name: "Mac"),
            tcpPort: 1716
        )
        defer { mac.stop() }

        // The phone announces a port the protocol does not reserve.
        let phone = UdpDiscovery(
            ownDeviceId: phoneId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: macPort,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { _ in }
        try await phone.start(
            identity: DeviceIdentity(id: phoneId, name: "Test Phone"),
            tcpPort: 9999
        )
        defer { phone.stop() }

        try await Task.sleep(for: .seconds(1))

        #expect(macLog.found.isEmpty)
    }

    /// The announce socket can be bound again and hears the network again.
    ///
    /// A socket that sends and never hears is what a Reconnect press is
    /// for: the bind is made fresh, and what arrives afterwards is heard.
    @Test("Restarting the announce socket keeps it hearing the network")
    func restartKeepsTheSocketHearing() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let macIdentity = DeviceIdentity(id: macId, name: "Mac")

        let macLog = UdpLog()
        let mac = UdpDiscovery(
            ownDeviceId: macId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: nil,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { event in
            if case .found(let device) = event { macLog.record(device) }
        }
        try await mac.start(identity: macIdentity, tcpPort: 1716)
        defer { mac.stop() }

        // The bind is made fresh. The port it took can change, so the phone
        // asks where the Mac listens now, the way it does on the network.
        let reboundPort = try #require(await mac.restart())

        let phoneId = DeviceId.generate()
        let phone = UdpDiscovery(
            ownDeviceId: phoneId,
            configuration: .init(
                listenPort: 0,
                broadcastAddress: "127.0.0.1",
                broadcastPort: reboundPort,
                broadcastInterval: 3600,
                acceptsLoopback: true
            ),
            eventLoopGroup: group
        ) { _ in }
        try await phone.start(
            identity: DeviceIdentity(id: phoneId, name: "Test Phone"),
            tcpPort: 1717
        )
        defer { phone.stop() }

        try await waitForDevice(macLog)
    }
}
