import Foundation
import NIOCore
import NIOPosix

/// Opens the connections to phones.
///
/// This app listens on a TCP port in the range the protocol reserves, so a
/// phone can connect to it, and it can also connect out to a phone it found
/// on the network. Both directions end up as a `PeerLink`.
public final class LinkProvider: @unchecked Sendable {
    /// Something the provider reports.
    public enum Event: Sendable {
        /// The listener is up and the phone can reach us on this port.
        case listening(UInt16)
        /// A phone is on the line. The link has just been created.
        ///
        /// The device id is known when we opened the connection. It is nil
        /// when the phone opened it, because then the id comes with the
        /// identity packet.
        case link(PeerLink, deviceId: String?)
        /// The link reported something.
        case linkEvent(PeerLink, PeerLink.Event)
        /// Something went wrong.
        case failure(LinkError)
    }

    /// The address the listener binds to.
    ///
    /// The IPv6 wildcard covers IPv4 too, because the socket is opened
    /// dual stack. One bind therefore serves the whole local network.
    private static let bindAddress = "::"

    /// How long a connection may sit idle before the first keepalive probe.
    private static let keepAliveIdleSeconds = 30
    /// How long to wait between keepalive probes.
    private static let keepAliveIntervalSeconds = 10
    /// How many unanswered probes mean the phone is gone.
    private static let keepAliveProbeCount = 3

    private let identity: DeviceIdentity
    private let tlsContext: TLSContext
    private let certificateStore: CertificateStore
    private let group: EventLoopGroup
    private let onEvent: @Sendable (Event) -> Void

    private let lock = NSLock()
    private var serverChannel: Channel?

    public init(
        identity: DeviceIdentity,
        tlsContext: TLSContext,
        certificateStore: CertificateStore,
        eventLoopGroup: EventLoopGroup,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.identity = identity
        self.tlsContext = tlsContext
        self.certificateStore = certificateStore
        self.group = eventLoopGroup
        self.onEvent = onEvent
    }

    // MARK: - Listening

    /// Binds a port and starts accepting connections.
    ///
    /// The protocol reserves a range of ports. The first one that is free is
    /// taken, and that is the port the app advertises.
    ///
    /// - Returns: The port the listener is on.
    @discardableResult
    public func startListening() async throws -> UInt16 {
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(.backlog, value: 256)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(.socketOption(.so_keepalive), value: 1)
            .childChannelOption(Self.keepAliveIdle, value: Int32(Self.keepAliveIdleSeconds))
            .childChannelOption(Self.keepAliveInterval, value: Int32(Self.keepAliveIntervalSeconds))
            .childChannelOption(Self.keepAliveProbes, value: Int32(Self.keepAliveProbeCount))
            .childChannelInitializer { [self] channel in
                // The phone opened the connection, so it is the TLS client and
                // we learn its name from the plaintext identity it sends.
                let box = LinkBox()
                let link = PeerLink(
                    role: .responder,
                    identity: identity,
                    tlsContext: tlsContext,
                    expectedDeviceId: nil,
                    pinnedCertificate: { [certificateStore] deviceId in
                        certificateStore.pinnedCertificate(for: deviceId)
                    },
                    onEvent: { event in
                        guard let link = box.link else { return }
                        self.onEvent(.linkEvent(link, event))
                    }
                )
                box.set(link)
                self.onEvent(.link(link, deviceId: nil))
                return channel.pipeline.addHandler(link)
            }

        var lastFailure: Error?
        for port in LanProtocol.minimumTCPPort...LanProtocol.maximumTCPPort {
            do {
                let channel = try await bootstrap.bind(host: Self.bindAddress, port: Int(port)).get()
                lock.withLock { serverChannel = channel }
                onEvent(.listening(port))
                return port
            } catch {
                // The port is taken, or the network is not ready. Try the
                // next one in the range.
                lastFailure = error
            }
        }

        onEvent(.failure(.transport(
            lastFailure?.localizedDescription ?? "No free port in the protocol range."
        )))
        throw lastFailure ?? LinkError.transport("No free port in the protocol range.")
    }

    /// Stops listening.
    public func stopListening() {
        let channel = lock.withLock { () -> Channel? in
            let channel = serverChannel
            serverChannel = nil
            return channel
        }
        channel?.close(promise: nil)
    }

    // MARK: - Connecting

    /// Connects to a phone we found on the network.
    ///
    /// We opened the connection, so we are the TLS server and the phone is
    /// the TLS client.
    ///
    /// The name of the phone can answer with more than one address. Each of
    /// them is tried in turn, the best one first, until one of them takes.
    /// A phone that answers with a link-local IPv6 address and an IPv4
    /// address is reached over IPv4, because the link-local one only works
    /// on the interface it came from.
    ///
    /// The name is looked up once. The socket library would ask the network
    /// the same question and wait for the same answer, so it is given the
    /// addresses instead of the name. A name the network does not know takes
    /// five seconds to say so, and the wait is paid once and not twice.
    public func connect(host: String, port: UInt16, deviceId: String) async throws -> PeerLink {
        try await connect(hosts: [host], port: port, deviceId: deviceId)
    }

    /// Connects to a phone, trying every place it may be at.
    ///
    /// The address the phone was heard at comes first. The name comes
    /// second: the phone's address changes when its WiFi flaps, and the name
    /// does not, so the name is looked up when it is tried and gives the
    /// address the phone has now.
    public func connect(hosts: [String], port: UInt16, deviceId: String) async throws -> PeerLink {
        var lastError: Error?
        for host in hosts where host.isEmpty == false {
            do {
                return try await connect(
                    toHost: host,
                    port: port,
                    deviceId: deviceId
                )
            } catch {
                lastError = error
                DebugLog.write(
                    "[CKonnekt] connect to \(host):\(port) failed: \(error.localizedDescription)"
                )
            }
        }

        let error = lastError ?? LinkError.transport("The phone could not be reached.")
        onEvent(.failure(.transport(error.localizedDescription)))
        throw error
    }

    /// Connects to one place a phone may be at.
    ///
    /// The name of the phone can answer with more than one address. Each of
    /// them is tried in turn, the best one first, until one of them takes.
    /// A phone that answers with a link-local IPv6 address and an IPv4
    /// address is reached over IPv4, because the link-local one only works
    /// on the interface it came from.
    ///
    /// The name is looked up once. The socket library would ask the network
    /// the same question and wait for the same answer, so it is given the
    /// addresses instead of the name. A name the network does not know takes
    /// five seconds to say so, and the wait is paid once and not twice.
    private func connect(
        toHost host: String,
        port: UInt16,
        deviceId: String
    ) async throws -> PeerLink {
        let answer = await Self.lookUp(host)
        let candidates = answer.addresses
        guard candidates.isEmpty == false else {
            let reason = answer.isUnknown
                ? "The name \(host) is not known to the network."
                : "The address of \(host) cannot be used."
            throw LinkError.transport(reason)
        }

        var lastError: Error?
        for candidate in candidates {
            do {
                return try await connect(
                    toAddress: candidate.address,
                    port: port,
                    deviceId: deviceId
                )
            } catch {
                lastError = error
                DebugLog.write(
                    "[CKonnekt] connect to \(candidate.address):\(port) failed: \(error.localizedDescription)"
                )
            }
        }

        // The answer for a name that did not work is forgotten, so the next
        // try asks the network again. The phone's address changes when its
        // WiFi flaps, and the name stays the same, so an answer that was
        // given before the phone moved is of no use.
        HostResolver.clearCache(for: host)

        let error = lastError ?? LinkError.transport("The phone could not be reached at \(host).")
        throw error
    }

    /// The queue the name lookups run on.
    ///
    /// A lookup can wait for the network for seconds. It does not belong on
    /// a thread that other work shares, because a thread that is held up
    /// there holds up everything that wants it.
    private static let lookupQueue = DispatchQueue(
        label: "com.ckonnekt.app.name-lookup",
        qos: .utility
    )

    /// Looks a name up without holding up the thread that asked.
    private static func lookUp(_ host: String) async -> HostResolver.Answer {
        await withCheckedContinuation { continuation in
            lookupQueue.async {
                continuation.resume(returning: HostResolver.resolve(host))
            }
        }
    }

    /// Opens one connection to one address.
    private func connect(
        toAddress address: String,
        port: UInt16,
        deviceId: String
    ) async throws -> PeerLink {
        let box = LinkBox()

        let bootstrap = ClientBootstrap(group: group)
            .channelOption(.socketOption(.so_keepalive), value: 1)
            .channelOption(Self.keepAliveIdle, value: Int32(Self.keepAliveIdleSeconds))
            .channelOption(Self.keepAliveInterval, value: Int32(Self.keepAliveIntervalSeconds))
            .channelOption(Self.keepAliveProbes, value: Int32(Self.keepAliveProbeCount))
            .channelInitializer { [self] channel in
                let link = PeerLink(
                    role: .initiator,
                    identity: identity,
                    tlsContext: tlsContext,
                    expectedDeviceId: deviceId,
                    pinnedCertificate: { [certificateStore] id in
                        certificateStore.pinnedCertificate(for: id)
                    },
                    onEvent: { event in
                        guard let link = box.link else { return }
                        self.onEvent(.linkEvent(link, event))
                    }
                )
                box.set(link)
                self.onEvent(.link(link, deviceId: deviceId))
                return channel.pipeline.addHandler(link)
            }

        do {
            _ = try await bootstrap.connect(host: address, port: Int(port)).get()
        } catch {
            // The caller reports the failure once, after every address has
            // been tried.
            throw error
        }

        guard let link = box.link else {
            throw LinkError.transport("The connection was made without a link.")
        }
        return link
    }

    // MARK: - Keepalive options

    /// The socket option that sets how long a connection may sit idle.
    ///
    /// These are the TCP level options. The socket level `SO_KEEPALIVE` has
    /// to be on for them to mean anything.
    static let keepAliveIdle = ChannelOptions.Types.SocketOption(
        level: IPPROTO_TCP,
        name: TCP_KEEPALIVE
    )
    /// The socket option that sets the gap between keepalive probes.
    static let keepAliveInterval = ChannelOptions.Types.SocketOption(
        level: IPPROTO_TCP,
        name: TCP_KEEPINTVL
    )
    /// The socket option that sets how many probes mean the peer is gone.
    static let keepAliveProbes = ChannelOptions.Types.SocketOption(
        level: IPPROTO_TCP,
        name: TCP_KEEPCNT
    )
}

/// Carries a link out of the channel initializer.
private final class LinkBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: PeerLink?

    func set(_ link: PeerLink) {
        lock.withLock { stored = link }
    }

    var link: PeerLink? {
        lock.withLock { stored }
    }
}
