import Foundation
import NIOCore
import NIOPosix

/// Runs the connection to the phones on the local network.
///
/// This is the part of the app that knows about the protocol. It starts the
/// listener, advertises this Mac, looks for phones, keeps one link per phone
/// alive and handles pairing.
///
/// Everything here is plain logic. The app turns the events into SwiftUI
/// state.
public final class ConnectionManager: @unchecked Sendable {
    /// A phone we know about.
    public struct Device: Sendable, Equatable, Identifiable {
        /// How the connection to the phone stands.
        public enum Status: String, Sendable {
            /// The phone was found but there is no link yet.
            case discovered = "Discovered"
            /// A link is being made.
            case connecting = "Connecting"
            /// The link is up.
            case connected = "Connected"
            /// The phone is gone.
            case offline = "Offline"
        }

        /// The device id. The phone uses the same id everywhere.
        public let id: String
        /// The name the phone shows.
        public var name: String
        /// The kind of device, such as `phone`.
        public var type: String
        /// The address the phone listens on.
        public var host: String
        /// The TCP port the phone listens on.
        public var port: UInt16
        /// The protocol version the phone speaks.
        public var protocolVersion: Int
        /// How the connection stands.
        public var status: Status
        /// Whether the two devices trust each other.
        public var isPaired: Bool
        /// When the phone was last seen.
        public var lastSeen: Date?
        /// How much battery the phone has, as a percentage.
        public var batteryPercent: Int?
        /// Whether the phone is charging.
        public var isCharging: Bool?

        public init(
            id: String,
            name: String,
            type: String = "unknown",
            host: String = "",
            port: UInt16 = 0,
            protocolVersion: Int = NetworkPacket.protocolVersion,
            status: Status = .discovered,
            isPaired: Bool = false,
            lastSeen: Date? = nil,
            batteryPercent: Int? = nil,
            isCharging: Bool? = nil
        ) {
            self.id = id
            self.name = name
            self.type = type
            self.host = host
            self.port = port
            self.protocolVersion = protocolVersion
            self.status = status
            self.isPaired = isPaired
            self.lastSeen = lastSeen
            self.batteryPercent = batteryPercent
            self.isCharging = isCharging
        }
    }

    /// How a pairing attempt ended.
    public enum PairingResult: Sendable, Equatable {
        /// The two devices trust each other now.
        case accepted
        /// The phone said no.
        case rejected
        /// The phone did not answer in time.
        case timedOut
        /// Something went wrong.
        case failed(String)
    }

    /// Something the manager reports.
    public enum Event: Sendable {
        /// The list of known phones changed.
        case devicesChanged([Device])
        /// A phone asked to pair with this Mac.
        case pairRequested(deviceId: String, name: String)
        /// A pairing attempt ended.
        case pairingFinished(deviceId: String, result: PairingResult)
        /// A packet arrived from a phone.
        case packet(deviceId: String, packet: NetworkPacket)
        /// Something went wrong.
        case failure(LinkError)
    }

    /// One phone, and the work around it.
    private final class Peer {
        var device: Device
        var link: PeerLink?
        var pairing = Pairing()
        /// How many times the link has been retried.
        var attempt = 0
        /// The task that waits before the next try.
        var retry: Task<Void, Never>?
        /// The task that gives up on a pairing that got no answer.
        var pairingTimeout: Task<Void, Never>?

        init(device: Device) {
            self.device = device
        }
    }

    /// The delays between retries, in seconds.
    ///
    /// The first try comes a second after the link drops. Then it waits
    /// longer each time, up to half a minute.
    private static let retryDelays: [TimeInterval] = [1, 2, 4, 8, 16, 30]

    /// How long the phone has to answer a pairing request.
    private static let pairingTimeout: TimeInterval = 30

    /// How far the clocks of the two devices may be apart, in seconds.
    ///
    /// The phone refuses a request whose timestamp is further away than
    /// this, and so do we.
    private static let clockTolerance: Int = 30

    private let certificateStore: CertificateStore
    private let deviceName: String
    private let onEvent: @Sendable (Event) -> Void
    private let group: EventLoopGroup

    private let lock = NSLock()
    private var peers: [String: Peer] = [:]
    private var identity: DeviceIdentity?
    private var tlsContext: TLSContext?
    private var linkProvider: LinkProvider?
    private var advertiser: BonjourAdvertiser?
    private var discovery: PeerDiscovery?
    private var udpDiscovery: UdpDiscovery?
    private var tcpPort: UInt16?
    private var started = false

    /// - Parameters:
    ///   - deviceName: The name this Mac shows on the phone.
    ///   - certificateStore: Where the identity and the pinned certificates
    ///     live.
    ///   - eventLoopGroup: The group the network work runs on.
    ///   - onEvent: Where the findings are reported.
    public init(
        deviceName: String? = nil,
        certificateStore: CertificateStore = .shared,
        eventLoopGroup: EventLoopGroup? = nil,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.certificateStore = certificateStore
        self.deviceName = deviceName ?? Host.current().localizedName ?? "Mac"
        self.group = eventLoopGroup ?? MultiThreadedEventLoopGroup(numberOfThreads: 2)
        self.onEvent = onEvent
    }

    // MARK: - Lifecycle

    /// Starts everything: the listener, the advertisement and the search.
    ///
    /// The order matters. The listener has to be up before the Mac is
    /// advertised, because the advertisement carries the port. The broadcast
    /// comes last, for the same reason.
    public func start() async {
        let alreadyStarted = lock.withLock { () -> Bool in
            guard started == false else { return true }
            started = true
            return false
        }
        guard alreadyStarted == false else { return }

        do {
            let host = try certificateStore.hostIdentity()
            let identity = DeviceIdentity(
                id: host.deviceId,
                name: deviceName,
                type: .desktop
            )
            let tlsContext = try TLSContext(identity: host)

            let provider = LinkProvider(
                identity: identity,
                tlsContext: tlsContext,
                certificateStore: certificateStore,
                eventLoopGroup: group
            ) { [weak self] event in
                self?.handle(providerEvent: event)
            }

            lock.withLock {
                self.identity = identity
                self.tlsContext = tlsContext
                self.linkProvider = provider
            }

            let port = try await provider.startListening()
            lock.withLock { tcpPort = port }

            // The advertisement carries the port, the device id, the name,
            // the kind and the protocol version.
            let advertiser = BonjourAdvertiser { [weak self] event in
                if case .failed(let error) = event { self?.onEvent(.failure(error)) }
            }
            advertiser.start(
                name: identity.id,
                port: port,
                record: .init(
                    id: identity.id,
                    name: identity.name,
                    type: identity.type.rawValue,
                    protocolVersion: identity.protocolVersion
                )
            )
            lock.withLock { self.advertiser = advertiser }

            // Bonjour is the primary way to find a phone. The UDP broadcast
            // is the fallback for networks where multicast does not get
            // through.
            let discovery = PeerDiscovery(ownDeviceId: identity.id) { [weak self] event in
                self?.handle(discoveryEvent: event)
            }
            discovery.start()
            lock.withLock { self.discovery = discovery }

            let udp = UdpDiscovery(
                ownDeviceId: identity.id,
                eventLoopGroup: group
            ) { [weak self] event in
                self?.handle(udpEvent: event)
            }
            try await udp.start(identity: identity, tcpPort: port)
            lock.withLock { udpDiscovery = udp }
        } catch {
            onEvent(.failure(.transport(error.localizedDescription)))
        }
    }

    /// Stops everything.
    public func stop() {
        let (provider, advertiser, discovery, udp, peers) = lock.withLock {
            () -> (LinkProvider?, BonjourAdvertiser?, PeerDiscovery?, UdpDiscovery?, [Peer]) in
            let peers = Array(self.peers.values)
            self.peers = [:]
            self.started = false
            return (self.linkProvider, self.advertiser, self.discovery, self.udpDiscovery, peers)
        }

        for peer in peers { peer.retry?.cancel(); peer.pairingTimeout?.cancel() }
        provider?.stopListening()
        advertiser?.stop()
        discovery?.stop()
        udp?.stop()
    }

    // MARK: - The device list

    /// The phones we know about.
    public var devices: [Device] {
        lock.withLock {
            peers.values
                .map(\.device)
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    /// The phone with that device id.
    public func device(id: String) -> Device? {
        lock.withLock { peers[id]?.device }
    }

    // MARK: - Pairing

    /// Asks the phone to pair with this Mac.
    ///
    /// The phone shows a prompt. The answer comes back as a pairing packet.
    public func pair(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer, let link = peer.link else {
            onEvent(.pairingFinished(deviceId: deviceId, result: .failed(
                "The phone is not connected."
            )))
            return
        }

        let packet = lock.withLock { peer.pairing.startRequesting() }
        link.send(packet)

        // The phone does not answer forever.
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.pairingTimeout))
            guard !Task.isCancelled else { return }
            self?.pairingTimedOut(deviceId: deviceId)
        }
        lock.withLock { peer.pairingTimeout?.cancel(); peer.pairingTimeout = timeout }
    }

    /// Accepts a pairing request the phone sent.
    public func acceptPairing(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer, let link = peer.link else { return }

        // The phone checks the clock when it asks. The answer it expects is
        // the same message, so the timestamp is left out of it.
        let packet = lock.withLock { peer.pairing.approve() }
        link.send(packet)

        pinCertificate(of: peer)
        onEvent(.pairingFinished(deviceId: deviceId, result: .accepted))
        publishDevices()
    }

    /// Turns down a pairing request the phone sent.
    public func cancelPairing(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer, let link = peer.link else { return }

        let packet = lock.withLock { peer.pairing.cancel() }
        link.send(packet)

        onEvent(.pairingFinished(deviceId: deviceId, result: .rejected))
        publishDevices()
    }

    /// Forgets a phone, and stops trusting it.
    public func unpair(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        if let peer, let link = peer.link {
            let packet = NetworkPacket(type: .pair, body: ["pair": .bool(false)])
            link.send(packet)
        }
        certificateStore.removePinnedCertificate(for: deviceId)
        lock.withLock {
            peers[deviceId]?.pairing.reset()
            peers[deviceId]?.device.isPaired = false
        }
        publishDevices()
    }

    /// Sends a packet to a phone.
    public func send(_ packet: NetworkPacket, to deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        peer?.link?.send(packet)
    }

    // MARK: - Events from the network

    private func handle(providerEvent event: LinkProvider.Event) {
        switch event {
        case .listening:
            break
        case .link(let link, let deviceId):
            // The phone opened the connection to us. We learn its id from
            // the identity packet it sends. When we opened the connection,
            // the id is already known, so the link is recorded right away.
            guard let deviceId else { return }
            lock.withLock { peers[deviceId]?.link = link }
        case .linkEvent(let link, let linkEvent):
            handle(linkEvent: linkEvent, on: link)
        case .failure(let error):
            onEvent(.failure(error))
        }
    }

    private func handle(discoveryEvent event: PeerDiscovery.Event) {
        switch event {
        case .found(let device):
            deviceFound(device)
        case .lost(let id):
            deviceLost(id)
        case .failure(let error):
            onEvent(.failure(error))
        }
    }

    private func handle(udpEvent event: UdpDiscovery.Event) {
        switch event {
        case .found(let device):
            deviceFound(device)
        case .failure(let error):
            onEvent(.failure(error))
        }
    }

    private func handle(linkEvent: PeerLink.Event, on link: PeerLink) {
        switch linkEvent {
        case .state(let state):
            handle(state: state, on: link)
        case .identity(let identity):
            identityArrived(identity, on: link)
        case .certificate:
            break
        case .packet(let packet):
            packetArrived(packet, on: link)
        }
    }

    // MARK: - Devices

    /// A phone was found on the network.
    private func deviceFound(_ found: DiscoveredDevice) {
        let needsConnect = lock.withLock { () -> Bool in
            if let peer = peers[found.id] {
                // We already know it. The address may have changed.
                peer.device.host = found.host
                peer.device.port = found.port
                peer.device.name = found.name
                peer.device.type = found.type == "unknown" ? peer.device.type : found.type
                peer.device.protocolVersion = found.protocolVersion
                return false
            }

            let device = Device(
                id: found.id,
                name: found.name,
                type: found.type == "unknown" ? "phone" : found.type,
                host: found.host,
                port: found.port,
                protocolVersion: found.protocolVersion,
                status: .discovered,
                isPaired: certificateStore.pinnedCertificate(for: found.id) != nil,
                lastSeen: Date()
            )
            peers[found.id] = Peer(device: device)
            return true
        }

        publishDevices()
        if needsConnect { connect(to: found) }
    }

    /// A phone left the network.
    private func deviceLost(_ id: String) {
        // The phone may still be reachable over the other path, so the link
        // decides. Here we only forget the address.
        lock.withLock {
            guard let peer = peers[id] else { return }
            peer.device.host = ""
        }
        publishDevices()
    }

    /// Makes a link to a phone.
    private func connect(to found: DiscoveredDevice) {
        guard let provider = lock.withLock({ linkProvider }) else { return }

        lock.withLock {
            peers[found.id]?.device.status = .connecting
        }
        publishDevices()

        Task { [weak self] in
            guard let self else { return }
            do {
                let link = try await provider.connect(
                    host: found.host,
                    port: found.port,
                    deviceId: found.id
                )
                self.lock.withLock {
                    self.peers[found.id]?.link = link
                }
            } catch {
                self.lock.withLock {
                    guard let peer = self.peers[found.id] else { return }
                    peer.device.status = .offline
                }
                self.publishDevices()
                self.scheduleRetry(for: found.id)
            }
        }
    }

    /// The phone told us who it is.
    private func identityArrived(_ identity: DeviceIdentity, on link: PeerLink) {
        lock.withLock {
            guard let peer = peers[identity.id] else {
                // A phone we did not find yet, for example one that connected
                // to us on its own.
                peers[identity.id] = Peer(device: Device(
                    id: identity.id,
                    name: identity.name,
                    type: identity.type.rawValue,
                    host: link.remoteHost ?? "",
                    status: .connected,
                    isPaired: certificateStore.pinnedCertificate(for: identity.id) != nil,
                    lastSeen: Date()
                ))
                return
            }
            peer.link = link
            peer.device.name = identity.name
            peer.device.type = identity.type.rawValue
            peer.device.status = .connected
            peer.device.lastSeen = Date()
            peer.device.isPaired = certificateStore.pinnedCertificate(for: identity.id) != nil
            peer.attempt = 0
        }
        publishDevices()
    }

    /// The link changed state.
    private func handle(state: PeerLink.State, on link: PeerLink) {
        switch state {
        case .ready:
            break
        case .failed(let error):
            guard let id = owner(of: link) else { return }
            lock.withLock {
                guard let peer = peers[id] else { return }
                peer.device.status = .offline
                peer.device.lastSeen = peer.device.lastSeen ?? Date()
            }
            publishDevices()
            if error != .closed { onEvent(.failure(error)) }
            scheduleRetry(for: id)
        case .closed:
            guard let id = owner(of: link) else { return }
            lock.withLock {
                guard let peer = peers[id] else { return }
                peer.device.status = .offline
                peer.link = nil
            }
            publishDevices()
            scheduleRetry(for: id)
        case .connecting, .handshaking:
            break
        }
    }

    /// A packet arrived from a phone.
    private func packetArrived(_ packet: NetworkPacket, on link: PeerLink) {
        guard let id = owner(of: link) else { return }

        if packet.type == NetworkPacket.PacketType.pair.rawValue {
            handle(pairPacket: packet, from: id)
            return
        }

        if packet.type == NetworkPacket.PacketType.battery.rawValue {
            lock.withLock {
                guard let peer = peers[id] else { return }
                peer.device.batteryPercent = packet.int("currentCharge")
                peer.device.isCharging = packet.bool("isCharging")
                peer.device.lastSeen = Date()
            }
            publishDevices()
        }

        onEvent(.packet(deviceId: id, packet: packet))
    }

    /// A pairing packet arrived.
    private func handle(pairPacket packet: NetworkPacket, from id: String) {
        let peer = lock.withLock { peers[id] }
        guard let peer else { return }

        let outcome = lock.withLock { peer.pairing.receive(packet) }

        switch outcome {
        case .ignore:
            break
        case .accepted:
            finishPairing(deviceId: id, result: .accepted)
        case .rejected:
            finishPairing(deviceId: id, result: .rejected)
        case .unpaired:
            certificateStore.removePinnedCertificate(for: id)
            lock.withLock { peer.device.isPaired = false }
            finishPairing(deviceId: id, result: .accepted)
        case .needsApproval:
            let name = lock.withLock { peer.device.name }
            onEvent(.pairRequested(deviceId: id, name: name))
        case .clockMismatch:
            finishPairing(deviceId: id, result: .failed(
                "The clocks on the two devices do not match."
            ))
        }
    }

    /// Ends a pairing attempt.
    private func finishPairing(deviceId: String, result: PairingResult) {
        let peer = lock.withLock { peers[deviceId] }
        lock.withLock {
            peer?.pairingTimeout?.cancel()
            peer?.pairingTimeout = nil
        }

        if result == .accepted, let peer { pinCertificate(of: peer) }

        onEvent(.pairingFinished(deviceId: deviceId, result: result))
        publishDevices()
    }

    /// The phone did not answer the pairing request in time.
    private func pairingTimedOut(deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        lock.withLock { peer?.pairing.timeOut() }
        finishPairing(deviceId: deviceId, result: .timedOut)
    }

    /// Remembers the certificate a phone showed, so the two trust each other.
    private func pinCertificate(of peer: Peer) {
        guard let certificate = peer.link?.peerCertificate else { return }
        do {
            try certificateStore.pin(certificate.der, for: peer.device.id)
            lock.withLock { peer.device.isPaired = true }
        } catch {
            onEvent(.failure(.transport(error.localizedDescription)))
        }
    }

    // MARK: - Keeping the link alive

    /// Waits a while and tries again.
    ///
    /// The wait grows with every try, up to half a minute.
    private func scheduleRetry(for deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer else { return }

        // A link that is still up does not need a new one.
        guard peer.link == nil || peer.device.status != .connected else { return }

        let delay = Self.retryDelays[min(peer.attempt, Self.retryDelays.count - 1)]
        peer.attempt += 1

        peer.retry?.cancel()
        peer.retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            guard let found = self.lock.withLock({ self.peers[deviceId] }) else { return }
            let device = found.device
            guard device.host.isEmpty == false else { return }
            self.connect(to: DiscoveredDevice(
                id: device.id,
                name: device.name,
                type: device.type,
                protocolVersion: device.protocolVersion,
                host: device.host,
                port: device.port
            ))
        }
    }

    // MARK: - Helpers

    /// The device id a link belongs to.
    private func owner(of link: PeerLink) -> String? {
        lock.withLock {
            peers.values.first { $0.link === link }?.device.id
        }
    }

    /// Tells the app that the device list changed.
    private func publishDevices() {
        onEvent(.devicesChanged(devices))
    }
}
