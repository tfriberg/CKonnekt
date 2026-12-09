import Foundation
import NIOCore
import NIOPosix

/// Finds phones through the UDP identity broadcast.
///
/// Bonjour is the primary path, because it carries the device id, name and
/// kind. This is the fallback for networks where multicast does not get
/// through: a device sends its identity packet to every address on the
/// network, and whoever receives it connects out over TCP.
///
/// The reference clients broadcast once when they start and again when the
/// network changes. This one repeats on a timer as well, so a phone that
/// starts later still finds the Mac.
///
/// See docs/research/protocol.md.
public final class UdpDiscovery: @unchecked Sendable {
    /// Something the discovery reports.
    public enum Event: Sendable {
        /// A phone announced itself.
        case found(DiscoveredDevice)
        /// Something went wrong.
        case failure(LinkError)
    }

    /// How the discovery is set up.
    public struct Configuration: Sendable {
        /// The port the identity broadcast arrives on.
        ///
        /// Zero asks the system for a free port, which is what a test wants.
        public var listenPort: UInt16
        /// The address the broadcast goes to.
        public var broadcastAddress: String
        /// The port the broadcast goes to.
        ///
        /// Nil means the port the listener bound to. The protocol uses one
        /// port for both.
        public var broadcastPort: UInt16?
        /// How often the broadcast is repeated, in seconds.
        public var broadcastInterval: TimeInterval
        /// Whether packets that came from this machine are accepted.
        ///
        /// The reference clients ignore them, because a phone is never on the
        /// loopback interface. A test needs them, because both ends of the
        /// test live on the same machine.
        public var acceptsLoopback: Bool

        public init(
            listenPort: UInt16 = LanProtocol.udpDiscoveryPort,
            broadcastAddress: String = "255.255.255.255",
            broadcastPort: UInt16? = LanProtocol.udpDiscoveryPort,
            broadcastInterval: TimeInterval = 30,
            acceptsLoopback: Bool = false
        ) {
            self.listenPort = listenPort
            self.broadcastAddress = broadcastAddress
            self.broadcastPort = broadcastPort
            self.broadcastInterval = broadcastInterval
            self.acceptsLoopback = acceptsLoopback
        }
    }

    /// How long two packets from the same device are ignored.
    ///
    /// The reference clients use the same idea, so a phone that broadcasts
    /// twice in a row does not cause two connections.
    private static let duplicateWindow: TimeInterval = 1

    private let ownDeviceId: String
    private let configuration: Configuration
    private let onEvent: @Sendable (Event) -> Void
    private let group: EventLoopGroup

    /// Whether the identity may go out right now.
    ///
    /// A phone that is already connected does not need to hear from the Mac
    /// again, and an announcement makes it open a second connection. The
    /// reference clients announce themselves once when they start and again
    /// when the network changes, so a phone never hears an announcement it
    /// did not ask for. This app repeats the announcement, so a phone that
    /// starts later still finds the Mac, but only while no phone is
    /// connected.
    private let shouldBroadcast: @Sendable () -> Bool

    private let lock = NSLock()
    private var channel: Channel?
    private var broadcastTask: RepeatedTask?
    private var lastSeen: [String: Date] = [:]
    /// The identity this Mac broadcasts.
    private var identity: DeviceIdentity?
    /// The port a phone should connect to.
    private var tcpPort: UInt16 = 0
    /// The port the broadcast goes to.
    private var broadcastPort: UInt16 = LanProtocol.udpDiscoveryPort

    /// - Parameters:
    ///   - ownDeviceId: This Mac's device id, so its own broadcast is ignored.
    ///   - configuration: How the discovery is set up.
    ///   - eventLoopGroup: The group the socket runs on.
    ///   - onEvent: Where the findings are reported.
    ///   - shouldBroadcast: Whether the identity may go out right now.
    public init(
        ownDeviceId: String,
        configuration: Configuration = Configuration(),
        eventLoopGroup: EventLoopGroup,
        onEvent: @escaping @Sendable (Event) -> Void,
        shouldBroadcast: @escaping @Sendable () -> Bool = { true }
    ) {
        self.ownDeviceId = ownDeviceId
        self.configuration = configuration
        self.group = eventLoopGroup
        self.onEvent = onEvent
        self.shouldBroadcast = shouldBroadcast
    }

    // MARK: - Lifecycle

    /// Binds the port and starts broadcasting.
    ///
    /// The broadcast carries the TCP port, so the listener has to be up
    /// before the first packet goes out.
    ///
    /// - Parameters:
    ///   - identity: This Mac's identity.
    ///   - tcpPort: The TCP port a phone should connect to.
    /// - Returns: The port the listener bound to.
    @discardableResult
    public func start(identity: DeviceIdentity, tcpPort: UInt16) async throws -> UInt16 {
        let handler = UdpIdentityHandler { [weak self] data, address in
            self?.handle(data: data, from: address)
        }

        // The socket both listens and sends. The reference clients do the
        // same, so the reply a phone sends back lands on the right port.
        let channel = try await DatagramBootstrap(group: group)
            .channelOption(.socketOption(.so_reuseaddr), value: 1)
            .channelOption(.socketOption(.so_broadcast), value: 1)
            .channelInitializer { channel in
                channel.pipeline.addHandler(handler)
            }
            .bind(host: "0.0.0.0", port: Int(configuration.listenPort))
            .get()

        lock.withLock { self.channel = channel }

        // The port the socket ended up on. The broadcast goes there when the
        // configuration does not name a port of its own.
        let boundPort = channel.localAddress?.port ?? Int(configuration.listenPort)

        lock.withLock {
            self.identity = identity
            self.tcpPort = tcpPort
            self.broadcastPort = configuration.broadcastPort ?? UInt16(boundPort)
        }

        // The first broadcast goes out right away. The phone needs to know
        // where to reach us before it can talk to us.
        sendBroadcast(
            identity: identity,
            tcpPort: tcpPort,
            port: configuration.broadcastPort ?? UInt16(boundPort),
            on: channel
        )

        let interval = Int64(max(1, Int(configuration.broadcastInterval)))
        let task = channel.eventLoop.scheduleRepeatedTask(
            initialDelay: .seconds(interval),
            delay: .seconds(interval)
        ) { [weak self] _ in
            guard let self else { return }
            // A phone that is connected already knows the Mac, and an
            // announcement makes it open a second connection. The reference
            // clients never do that, because they only announce themselves
            // when they start and when the network changes.
            guard self.shouldBroadcast() else {
                DebugLog.write(
                    "[CKonnekt] the identity is not announced: a phone is connected"
                )
                return
            }
            // The identity is read for every broadcast, so a name the user
            // changes is in the next one.
            let (identity, port, channel) = self.lock.withLock { () -> (DeviceIdentity?, UInt16, Channel?) in
                (self.identity, self.broadcastPort, self.channel)
            }
            guard let identity, let channel else { return }
            self.sendBroadcast(
                identity: identity,
                tcpPort: tcpPort,
                port: port,
                on: channel
            )
        }
        lock.withLock { broadcastTask = task }

        return UInt16(boundPort)
    }

    /// Changes the identity this Mac broadcasts.
    ///
    /// The name of the Mac is part of the identity, so a rename changes
    /// what goes out. The next broadcast carries the new name.
    public func updateIdentity(_ identity: DeviceIdentity) {
        lock.withLock { self.identity = identity }
    }

    /// Binds the announce socket again.
    ///
    /// A socket that sends and never hears is not worth diagnosing from the
    /// inside: nothing arrives, so nothing says why. The user pressing
    /// Reconnect is the word that the network state is stale, so the socket
    /// is made fresh — the same thing a restart of the app does — and the
    /// next announce goes out of the new bind. Nothing else changes: the
    /// identity, the port and the answering rules are all kept. The port
    /// the new bind took comes back, because it can change.
    @discardableResult
    public func restart() async -> UInt16? {
        let (identity, tcpPort) = lock.withLock { (self.identity, self.tcpPort) }
        guard let identity else { return nil }
        stop()
        do {
            let port = try await start(identity: identity, tcpPort: tcpPort)
            DebugLog.write("[CKonnekt] the announce socket is bound again")
            return port
        } catch {
            DebugLog.write(
                "[CKonnekt] the announce socket could not be bound again: "
                    + "\(error.localizedDescription)"
            )
            return nil
        }
    }

    /// Stops listening and broadcasting.
    public func stop() {
        let (channel, task) = lock.withLock { () -> (Channel?, RepeatedTask?) in
            let channel = self.channel
            let task = self.broadcastTask
            self.channel = nil
            self.broadcastTask = nil
            self.identity = nil
            self.lastSeen = [:]
            return (channel, task)
        }
        task?.cancel()
        channel?.close(promise: nil)
    }

    // MARK: - Broadcasting

    /// Sends the identity packet again, right away.
    ///
    /// The broadcast is repeated when the app asks for a scan, so a phone
    /// that did not answer the first time is asked again.
    public func broadcastNow() {
        let (identity, tcpPort, port, channel) = lock.withLock { () -> (DeviceIdentity?, UInt16, UInt16, Channel?) in
            (self.identity, self.tcpPort, self.broadcastPort, self.channel)
        }
        guard let identity, let channel else { return }
        sendBroadcast(identity: identity, tcpPort: tcpPort, port: port, on: channel)
    }

    /// Sends the identity packet to one address.
    ///
    /// The stock desktop client does this when a connection to a device
    /// fails: the device learns where this Mac is and can open a connection
    /// to it instead. The packet goes to that one address, so the rest of
    /// the network is left alone.
    public func sendIdentity(to host: String, port: UInt16) {
        let (identity, tcpPort, channel) = lock.withLock { () -> (DeviceIdentity?, UInt16, Channel?) in
            (self.identity, self.tcpPort, self.channel)
        }
        guard let identity, let channel else { return }
        guard let address = try? SocketAddress(ipAddress: host, port: Int(port)) else {
            return
        }
        let packet = identity.discoveryPacket(tcpPort: Int(tcpPort))
        let buffer = ByteBuffer(bytes: packet.json)
        DebugLog.write(
            "[CKonnekt] told \(host) where this Mac is, after the call failed"
        )
        let envelope = AddressedEnvelope(remoteAddress: address, data: buffer)
        channel.writeAndFlush(envelope, promise: nil)
    }

    /// Sends the identity packet to every address on the network.
    private func sendBroadcast(
        identity: DeviceIdentity,
        tcpPort: UInt16,
        port: UInt16,
        on channel: Channel
    ) {
        let packet = identity.discoveryPacket(tcpPort: Int(tcpPort))
        let buffer = ByteBuffer(bytes: packet.json)

        guard let address = try? SocketAddress(
            ipAddress: configuration.broadcastAddress,
            port: Int(port)
        ) else {
            onEvent(.failure(.transport(
                "The broadcast address \(configuration.broadcastAddress) is not usable."
            )))
            return
        }

        // The announcement is told apart from the rest of the traffic in the
        // log, because a phone that hears it opens a connection to this Mac.
        DebugLog.write(
            "[CKonnekt] announced \(identity.name) on the network at port \(tcpPort)"
        )
        let envelope = AddressedEnvelope(remoteAddress: address, data: buffer)
        channel.writeAndFlush(envelope, promise: nil)
    }

    // MARK: - Receiving

    /// Reads one identity packet.
    private func handle(data: Data, from address: SocketAddress) {
        guard let packet = NetworkPacket.parse(data),
              packet.type == NetworkPacket.PacketType.identity.rawValue,
              let device = DeviceIdentity(packet: packet),
              DeviceId.isValid(device.id),
              device.id != ownDeviceId
        else { return }

        DebugLog.write(
            "[CKonnekt] udp identity from \(device.id) at \(address.ipAddress ?? "?")"
        )

        // The phone has to speak the protocol version this app speaks.
        guard device.protocolVersion >= NetworkPacket.protocolVersion else { return }

        // The TCP port has to be in the range the protocol reserves.
        guard let tcpPort = packet.int("tcpPort"),
              let port = UInt16(exactly: tcpPort),
              (LanProtocol.minimumTCPPort...LanProtocol.maximumTCPPort).contains(port)
        else { return }

        // A phone is never on this machine, unless this is a test.
        if !configuration.acceptsLoopback, let host = address.ipAddress, Self.isLoopback(host) {
            return
        }

        // Two packets in a row from the same device are one device.
        let now = Date()
        let isDuplicate = lock.withLock { () -> Bool in
            if let seen = lastSeen[device.id], now.timeIntervalSince(seen) < Self.duplicateWindow {
                return true
            }
            lastSeen[device.id] = now
            return false
        }
        guard isDuplicate == false else { return }

        guard let host = address.ipAddress else { return }

        onEvent(.found(DiscoveredDevice(
            id: device.id,
            name: device.name,
            type: packet.string("deviceType") ?? "unknown",
            protocolVersion: device.protocolVersion,
            host: host,
            port: port
        )))
    }

    /// True when the address belongs to this machine.
    private static func isLoopback(_ host: String) -> Bool {
        host == "::1" || host.hasPrefix("127.")
    }
}

/// Reads the identity packets that arrive over UDP.
private final class UdpIdentityHandler: ChannelDuplexHandler, Sendable {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>
    typealias OutboundIn = AddressedEnvelope<ByteBuffer>

    let onPacket: @Sendable (Data, SocketAddress) -> Void

    init(onPacket: @escaping @Sendable (Data, SocketAddress) -> Void) {
        self.onPacket = onPacket
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var envelope = unwrapInboundIn(data)
        let bytes = envelope.data.readBytes(length: envelope.data.readableBytes) ?? []
        onPacket(Data(bytes), envelope.remoteAddress)
    }
}
