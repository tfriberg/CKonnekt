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
        ///
        /// This is the plain address the phone was heard at, when the Mac
        /// knows one. It is the name the phone announces when it does not.
        public var host: String
        /// The name the phone announces on the network.
        ///
        /// The name is kept next to the address, because the address goes
        /// stale when the phone's WiFi flaps and the name does not. The name
        /// is looked up only when the address cannot be reached.
        public var hostName: String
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
        /// The packet types the phone says it accepts.
        ///
        /// The phone sends these in its identity packet. A phone that takes
        /// images on the clipboard says so here, and one that does not, does
        /// not.
        public var incomingCapabilities: Set<String> = []
        /// The packet types the phone says it sends.
        ///
        /// The phone sends these in its identity packet too. A phone that
        /// reports its calls says so here, and one that does not, does not.
        ///
        /// The two lists are what the phone's app has, not what the phone may
        /// do right now. A plugin that is switched off on the phone, or a
        /// permission that is missing, is still on the list.
        public var outgoingCapabilities: Set<String> = []
        /// True when the phone has said which packet types it takes and sends.
        ///
        /// The lists arrive with the identity packet. Until then they are
        /// empty, and an empty list means "not known yet" rather than "takes
        /// nothing".
        public var hasAdvertisedCapabilities = false
        /// The trust lifecycle this device snapshot belongs to.
        ///
        /// Device-list events can be delivered out of order. The epoch lets
        /// the app ignore a snapshot from an older trust relationship.
        public var trustEpoch: UUID = UUID()

        public init(
            id: String,
            name: String,
            type: String = "unknown",
            host: String = "",
            port: UInt16 = 0,
            hostName: String = "",
            protocolVersion: Int = NetworkPacket.protocolVersion,
            status: Status = .discovered,
            isPaired: Bool = false,
            lastSeen: Date? = nil,
            batteryPercent: Int? = nil,
            isCharging: Bool? = nil,
            incomingCapabilities: Set<String> = [],
            outgoingCapabilities: Set<String> = [],
            hasAdvertisedCapabilities: Bool = false,
            trustEpoch: UUID = UUID()
        ) {
            self.id = id
            self.name = name
            self.type = type
            self.host = host
            self.port = port
            self.hostName = hostName
            self.protocolVersion = protocolVersion
            self.status = status
            self.isPaired = isPaired
            self.lastSeen = lastSeen
            self.batteryPercent = batteryPercent
            self.isCharging = isCharging
            self.incomingCapabilities = incomingCapabilities
            self.outgoingCapabilities = outgoingCapabilities
            self.hasAdvertisedCapabilities = hasAdvertisedCapabilities
            self.trustEpoch = trustEpoch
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
        ///
        /// `replacesExistingTrust` is true when the phone was already trusted
        /// and its request starts a new trust relationship. The app must end
        /// the old relationship before it shows the approval.
        case pairRequested(
            deviceId: String,
            name: String,
            replacesExistingTrust: Bool,
            trustEpoch: UUID
        )
        /// The phone's trust relationship ended.
        case trustRevoked(deviceId: String, trustEpoch: UUID)
        /// A pairing attempt ended.
        case pairingFinished(
            deviceId: String,
            result: PairingResult,
            trustEpoch: UUID
        )
        /// A packet arrived from a phone.
        case packet(
            deviceId: String,
            packet: NetworkPacket,
            receivedAt: Date,
            trustEpoch: UUID
        )
        /// The Mac asked the phone for the alerts it is showing right now.
        case notificationRefreshRequested(
            deviceId: String,
            requestedAt: Date,
            trustEpoch: UUID
        )
        /// The search for phones on the network failed.
        case discoveryFailed(LinkError)
        /// Something went wrong.
        case failure(LinkError)
        /// A file is on its way.
        case transferProgress(
            deviceId: String,
            transferId: String,
            sent: Int,
            total: Int,
            trustEpoch: UUID
        )
        /// A file arrived, or did not.
        case transferFinished(
            deviceId: String,
            transferId: String,
            ok: Bool,
            message: String,
            trustEpoch: UUID
        )
        /// An image came from the phone's clipboard.
        case clipboardImage(
            deviceId: String,
            filename: String,
            data: Data,
            trustEpoch: UUID
        )
        /// A full file attached to a message came from the phone.
        case smsAttachment(
            deviceId: String,
            uniqueIdentifier: String,
            data: Data,
            trustEpoch: UUID
        )
        /// The app icon for a phone notification came from the phone.
        case notificationIcon(
            deviceId: String,
            notificationId: String,
            hash: String,
            data: Data,
            trustEpoch: UUID
        )
        /// The app icon for a phone notification did not arrive.
        case notificationIconUnavailable(
            deviceId: String,
            notificationId: String,
            hash: String,
            trustEpoch: UUID
        )
    }

    /// One phone, and the work around it.
    private final class Peer {
        var device: Device
        /// The link the phone and this Mac talk over.
        var link: PeerLink?
        /// A link that was opened but has not identified itself yet.
        ///
        /// The phone may open a connection to this Mac at the same time as
        /// this Mac opens one to the phone. The link waits here until the
        /// phone has said who it is, so the two can be told apart.
        var pendingLink: PeerLink?
        var pairing: Pairing
        /// A token that changes whenever this phone's connection lifecycle
        /// restarts.
        ///
        /// It rejects an outbound connection that finishes after the phone was
        /// removed or its trust was replaced.
        var generation = UUID()
        /// The trust epoch for the current relationship.
        ///
        /// Every packet, payload operation, link, and event carries the epoch
        /// it was admitted under. Work from an earlier relationship is
        /// rejected after a revoke or a new pairing.
        var trustEpoch: UUID
        /// The lifecycle boundary at which this trust relationship began.
        ///
        /// Links carry the boundary at which they were accepted. A link that
        /// was accepted before the current trust relationship is stale.
        var trustSerial: UInt64
        /// A pairing request that is waiting for the link to come up.
        var pendingPairPacket: NetworkPacket?
        /// True when this phone had trust that ended earlier in this session.
        ///
        /// A phone can unpair the Mac and ask to pair again before the app
        /// has handled the revocation event. The new request still has to
        /// finish the old relationship's local work.
        var hasRevokedTrust = false
        /// True when the phone has been asked for the alerts it is showing.
        var didAskForNotifications = false
        /// True when the phone has said which packet types it takes.
        ///
        /// The list arrives with the identity packet inside the encrypted
        /// channel. Until then the list is empty, and an empty list means
        /// "not known yet" rather than "takes nothing".
        var hasAdvertisedCapabilities = false
        /// How many times the link has been retried.
        var attempt = 0
        /// When the Mac last called this phone.
        ///
        /// A phone that is on the network announces itself every few seconds.
        /// The Mac calls it when it hears from it, but not every time.
        var lastCallAt: Date?
        /// The task that waits before the next try.
        var retry: Task<Void, Never>?
        /// The task that gives up on a pairing that got no answer.
        var pairingTimeout: Task<Void, Never>?

        init(
            device: Device,
            trustEpoch: UUID = UUID(),
            trustSerial: UInt64 = 0
        ) {
            self.device = device
            self.pairing = Pairing(isTrusted: device.isPaired)
            self.trustEpoch = trustEpoch
            self.trustSerial = trustSerial
        }
    }

    /// What happened when the phone's certificate was saved.
    private enum TrustPinResult {
        case pinned
        case failed(String)
    }

    /// Why a phone's trust is being revoked.
    private enum TrustRevocationMode {
        /// The trust relationship is over. Old links are closed.
        case unpair
        /// A trusted phone asked to pair again. The old trust ends, but the
        /// current link stays open for the new request.
        case replace
    }

    /// The task and cancellation state for one payload operation.
    struct PayloadOperationState {
        var task: Task<Void, Never>?
        var cancelled = false
        /// The visible transfer this operation belongs to, when it has one.
        var transferId: String?
        /// The trust relationship that admitted the operation.
        var trustEpoch: UUID
    }

    /// How long the phone has to answer a pairing request.
    private static let pairingTimeout: TimeInterval = 30

    /// How far the clocks of the two devices may be apart, in seconds.
    ///
    /// The phone refuses a request whose timestamp is further away than
    /// this, and so do we.
    private static let clockTolerance: Int = 30

    private let certificateStore: CertificateStore
    /// The name this Mac shows on the phone.
    ///
    /// The user can change it. The change is announced again, so the phone
    /// picks it up without the pairing being touched.
    private var deviceName: String
    private let onEvent: @Sendable (Event) -> Void
    private let group: EventLoopGroup
    /// Whether the Mac can currently turn remote key presses into macOS key
    /// events. The app supplies this because Accessibility permission belongs
    /// to the app, not to the network layer.
    private let remoteKeyboardAvailable: @Sendable () -> Bool

    private let lock = NSLock()
    private var peers: [String: Peer] = [:]
    /// The payload tasks that are running for each phone.
    ///
    /// Removing a phone cancels these tasks. That closes the second TLS
    /// socket used by a file, clipboard image, or attachment transfer.
    private var payloadOperations: [String: [UUID: PayloadOperationState]] = [:]
    /// The boundary at which each accepted link entered the manager.
    ///
    /// The boundary is compared with the phone's current trust boundary when
    /// the link identifies itself. A link left over from an earlier trust
    /// relationship is closed instead of becoming the phone's live link.
    private var linkAdmissions: [ObjectIdentifier: UInt64] = [:]
    /// Inbound links that have not completed the encrypted identity exchange.
    ///
    /// The plaintext identity may already name the phone. A scoped trust
    /// revocation closes such a link before it can become live.
    private var unidentifiedLinks: [ObjectIdentifier: PeerLink] = [:]
    /// The trust epoch carried by each accepted link.
    ///
    /// A link from an old trust relationship keeps its old epoch. Packets on
    /// that link are ignored after the phone is paired again.
    private var linkTrustEpochs: [ObjectIdentifier: UUID] = [:]
    /// The current trust epoch for every phone the manager has seen.
    ///
    /// The epoch stays after a phone is unpaired. That lets the app recognize
    /// the revocation itself while still rejecting every event from the old
    /// relationship.
    private var trustEpochs: [String: UUID] = [:]
    /// The next lifecycle boundary.
    private var nextLifecycleSerial: UInt64 = 0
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
    ///   - remoteKeyboardAvailable: Whether remote keyboard input can reach
    ///     macOS right now.
    ///   - onEvent: Where the findings are reported.
    public init(
        deviceName: String? = nil,
        certificateStore: CertificateStore = .shared,
        eventLoopGroup: EventLoopGroup? = nil,
        remoteKeyboardAvailable: @escaping @Sendable () -> Bool = { true },
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.certificateStore = certificateStore
        self.deviceName = deviceName ?? AnnouncedName.defaultName()
        self.group = eventLoopGroup ?? MultiThreadedEventLoopGroup(numberOfThreads: 2)
        self.remoteKeyboardAvailable = remoteKeyboardAvailable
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
            } shouldBroadcast: { [weak self] in
                self?.mayAnnounceItself ?? true
            }
            try await udp.start(identity: identity, tcpPort: port)
            lock.withLock { udpDiscovery = udp }
        } catch {
            onEvent(.failure(.transport(error.localizedDescription)))
        }
    }

    /// Whether the Mac may announce itself on the network right now.
    ///
    /// A phone that is connected already knows the Mac, and an announcement
    /// makes it open a second connection. The second connection replaces the
    /// first one, and the phone asks for everything again when it comes up.
    /// The reference clients only announce themselves when they start and
    /// when the network changes, so a phone never hears an announcement it
    /// did not ask for.
    ///
    /// The Mac stays quiet when every phone it knows is connected, and
    /// announces itself while one of them is away. A phone that comes back
    /// can then find the Mac, even when another phone is connected and kept
    /// the Mac quiet before.
    /// The Mac stays quiet while every phone it knows is connected. A phone
    /// that is away finds the Mac another way: it announces itself, and the
    /// Mac calls it at the address it was heard at.
    private var mayAnnounceItself: Bool {
        lock.withLock {
            AnnounceRule.shouldAnnounce(peers: peers.values.map { peer in
                AnnounceRule.Peer(
                    isPaired: peer.device.isPaired,
                    hasLink: peer.link != nil
                )
            })
        }
    }

    /// Looks for the devices on the network again.
    ///
    /// The browse is started afresh and the identity packet goes out at
    /// once, so the search asks the network a new question instead of
    /// waiting for the next announcement. This is what the scan in the
    /// pairing sheet does.
    public func scan() {
        let (discovery, udp) = lock.withLock { () -> (PeerDiscovery?, UdpDiscovery?) in
            (self.discovery, self.udpDiscovery)
        }
        discovery?.restart()
        udp?.broadcastNow()
    }

    /// Changes the name this Mac shows on the phone.
    ///
    /// The name is cleaned up the way the phone cleans it up, so the user
    /// cannot put a character in it that the phone would not take. The
    /// announcement carries the new name at once, and the phones that are
    /// already connected are told about it in the next identity packet.
    ///
    /// - Parameter name: The name the user chose.
    public func updateDeviceName(_ name: String) {
        let announced = AnnouncedName.sanitize(name)
        guard announced.isEmpty == false else { return }

        let (identity, advertiser, udp) = lock.withLock { () -> (DeviceIdentity?, BonjourAdvertiser?, UdpDiscovery?) in
            deviceName = announced
            guard let current = self.identity else { return (nil, nil, nil) }
            let updated = DeviceIdentity(
                id: current.id,
                name: announced,
                type: current.type,
                protocolVersion: current.protocolVersion,
                incomingCapabilities: current.incomingCapabilities,
                outgoingCapabilities: current.outgoingCapabilities
            )
            self.identity = updated
            return (updated, self.advertiser, self.udpDiscovery)
        }
        guard let identity else { return }

        // The advertisement and the broadcast both carry the name in the
        // clear, so both are told about the change.
        advertiser?.update(record: .init(
            id: identity.id,
            name: identity.name,
            type: identity.type.rawValue,
            protocolVersion: identity.protocolVersion
        ))
        udp?.updateIdentity(identity)
        udp?.broadcastNow()
        DebugLog.write("[CKonnekt] the Mac now calls itself \(identity.name)")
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

        for peer in peers {
            peer.retry?.cancel()
            peer.pairingTimeout?.cancel()
            cancelPayloadOperations(for: peer.device.id)
        }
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
                .map { Self.snapshot(of: $0) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    /// The phone with that device id.
    public func device(id: String) -> Device? {
        lock.withLock { peers[id].map { Self.snapshot(of: $0) } }
    }

    /// One phone as the app sees it.
    ///
    /// The trust epoch belongs to the snapshot. It lets the app ignore a
    /// device-list event from an older trust relationship.
    private static func snapshot(of peer: Peer) -> Device {
        var snapshot = peer.device
        snapshot.trustEpoch = peer.trustEpoch
        return snapshot
    }

    /// True when the phone says it takes packets of that type.
    ///
    /// The phone lists the types it accepts in its identity packet. A phone
    /// that has not sent one yet is asked, so the answer is not known until
    /// the link is up.
    public func accepts(_ packetType: String, from deviceId: String) -> Bool {
        lock.withLock { peers[deviceId]?.device.incomingCapabilities.contains(packetType) ?? false }
    }

    /// The code the two devices show while the user approves a pairing.
    ///
    /// The phone shows the same code, so the user can see that both screens
    /// carry the same thing. It is worked out from the two certificates and
    /// from the timestamp of the pairing request, so both sides reach the
    /// same answer.
    ///
    /// - Parameter deviceId: The phone that is pairing.
    /// - Returns: The code, or nil when there is no pairing in progress or
    ///   when it cannot be worked out.
    public func pairingVerificationKey(for deviceId: String) -> String? {
        let (timestamp, protocolVersion, peerCertificate) = lock.withLock { () -> (Int?, Int, Data?) in
            guard let peer = peers[deviceId] else { return (nil, NetworkPacket.protocolVersion, nil) }
            return (
                peer.pairing.requestTimestamp,
                peer.device.protocolVersion,
                peer.link?.peerCertificate?.der
            )
        }
        guard let timestamp, let peerCertificate else { return nil }
        guard let host = try? certificateStore.hostIdentity() else { return nil }
        return PairingVerificationKey.make(
            ownCertificate: host.certificateData,
            peerCertificate: peerCertificate,
            timestamp: timestamp,
            protocolVersion: protocolVersion
        )
    }

    /// The fingerprint of the certificate a phone showed, in the form the
    /// KDE Connect apps show.
    ///
    /// - Parameter deviceId: The phone whose certificate is asked for.
    public func peerCertificateFingerprint(for deviceId: String) -> String? {
        lock.withLock { peers[deviceId]?.link?.peerCertificate?.fingerprint }
    }

    /// The current trust epoch for one phone.
    ///
    /// The epoch changes when trust is revoked, reset for a new pairing, or
    /// established. Asynchronous events carry the epoch they were admitted
    /// under, so the app can reject work from an earlier relationship.
    public func trustEpoch(for deviceId: String) -> UUID? {
        lock.withLock { trustEpochs[deviceId] }
    }

    /// True when an event belongs to the phone's current trusted lifecycle.
    ///
    /// The connection manager is the authority for trust. The app's cached
    /// device list is not used as a fallback, because the two event queues can
    /// arrive in a different order.
    public func acceptsEvent(from deviceId: String, trustEpoch: UUID) -> Bool {
        lock.withLock {
            guard let peer = peers[deviceId] else { return false }
            return peer.device.isPaired && peer.trustEpoch == trustEpoch
        }
    }

    /// True when a device-list snapshot belongs to the phone's current trust
    /// lifecycle.
    ///
    /// The snapshot itself is allowed to describe an unpaired phone. Only its
    /// epoch has to be current, so an old paired snapshot cannot overwrite a
    /// newer revoked state in the app.
    public func acceptsDeviceSnapshot(_ device: Device) -> Bool {
        lock.withLock {
            guard let peer = peers[device.id] else { return true }
            return peer.trustEpoch == device.trustEpoch
        }
    }

    /// Remembers where a phone was last seen.
    ///
    /// The address of a phone changes when it takes another network, so the
    /// name is kept and resolved again when the link is made. A paired phone
    /// is reached at once, without waiting for the search to find it.
    public func remember(
        host: String,
        port: UInt16,
        name: String,
        type: String = "unknown",
        for deviceId: String
    ) {
        guard host.isEmpty == false else { return }

        let shouldConnect = lock.withLock { () -> Bool in
            let isPaired = certificateStore.pinnedCertificate(for: deviceId) != nil
            let trustEpoch = trustEpochs[deviceId] ?? UUID()
            trustEpochs[deviceId] = trustEpoch
            let peer = peers[deviceId] ?? Peer(device: Device(
                id: deviceId,
                name: name,
                type: type,
                host: host,
                port: port,
                status: .discovered,
                isPaired: isPaired,
                lastSeen: Date()
            ), trustEpoch: trustEpoch)
            peer.device.host = host
            peer.device.port = port
            // A remembered name is the way back to a phone that has moved.
            // The address it stands for is looked up when the link is made.
            if PlainAddress.address(of: host) == nil {
                peer.device.hostName = host
            }
            if peer.device.name.isEmpty { peer.device.name = name }
            // The kind is remembered with the address. A computer that was
            // paired is not turned into a phone when the app starts.
            if peer.device.type == "unknown" { peer.device.type = type }
            peers[deviceId] = peer
            return peer.device.isPaired && peer.link == nil && peer.pendingLink == nil
        }

        publishDevices()
        guard shouldConnect else { return }
        connect(to: DiscoveredDevice(
            id: deviceId,
            name: name,
            type: type,
            protocolVersion: NetworkPacket.protocolVersion,
            host: host,
            port: port,
            hostName: PlainAddress.address(of: host) == nil ? host : ""
        ))
    }

    // MARK: - Pairing

    /// Asks the phone to pair with this Mac.
    ///
    /// The phone shows a prompt. The answer comes back as a pairing packet.
    public func pair(with deviceId: String) {
        let result = lock.withLock { () -> (NetworkPacket, UUID)? in
            guard let peer = peers[deviceId], peer.device.isPaired == false else {
                return nil
            }
            let packet = peer.pairing.startRequesting()
            let epoch = rotateTrustEpochLocked(for: peer)
            return (packet, epoch)
        }
        guard let (packet, epoch) = result else {
            let epoch = lock.withLock { () -> UUID in
                let epoch = trustEpochs[deviceId] ?? UUID()
                trustEpochs[deviceId] = epoch
                return epoch
            }
            onEvent(.pairingFinished(
                deviceId: deviceId,
                result: .failed("The device is not connected."),
                trustEpoch: epoch
            ))
            return
        }
        let peer = lock.withLock { peers[deviceId] }

        // The phone may still be connecting. The request goes out as soon as
        // the link is ready to carry it.
        if peer?.link?.state == .ready {
            peer?.link?.send(packet)
        } else {
            lock.withLock { peers[deviceId]?.pendingPairPacket = packet }
        }

        // The phone does not answer forever.
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.pairingTimeout))
            guard !Task.isCancelled else { return }
            self?.pairingTimedOut(deviceId: deviceId, trustEpoch: epoch)
        }
        lock.withLock {
            peers[deviceId]?.pairingTimeout?.cancel()
            peers[deviceId]?.pairingTimeout = timeout
        }
    }

    /// Accepts a pairing request the phone sent.
    public func acceptPairing(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer, let link = peer.link else { return }
        guard lock.withLock({ peer.pairing.state == .requestedByPeer }) else { return }

        // The phone checks the clock when it asks. The answer it expects is
        // the same message, so the timestamp is left out of it.
        let packet = lock.withLock { peer.pairing.approve() }
        link.send(packet)

        switch pinCertificate(of: peer) {
        case .pinned:
            let epoch = lock.withLock { peer.trustEpoch }
            onEvent(.pairingFinished(
                deviceId: deviceId,
                result: .accepted,
                trustEpoch: epoch
            ))
        case .failed(let reason):
            // The protocol answer alone is not a successful pairing. The Mac
            // must also keep the phone's certificate as its trust anchor.
            link.send(NetworkPacket(type: .pair, body: ["pair": .bool(false)]))
            let epoch = revokeTrust(for: deviceId, mode: .unpair)
            onEvent(.pairingFinished(
                deviceId: deviceId,
                result: .failed("The phone could not be trusted: \(reason)"),
                trustEpoch: epoch
            ))
        }
        publishDevices()
    }

    /// Turns down a pairing request the phone sent.
    public func cancelPairing(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer, let link = peer.link else { return }

        let isTrusted = lock.withLock {
            peer.device.isPaired || peer.pairing.isTrusted
        }
        if isTrusted {
            // Turning down a request from a phone that is already trusted
            // also ends that trust. The phone and the certificate store must
            // agree that the relationship is over.
            link.send(Pairing.reject())
            let epoch = revokeTrust(for: deviceId, mode: .unpair)
            onEvent(.pairingFinished(
                deviceId: deviceId,
                result: .rejected,
                trustEpoch: epoch
            ))
            return
        }

        let packet = lock.withLock { peer.pairing.cancel() }
        link.send(packet)

        let epoch = lock.withLock { peer.trustEpoch }
        onEvent(.pairingFinished(
            deviceId: deviceId,
            result: .rejected,
            trustEpoch: epoch
        ))
        publishDevices()
    }

    /// Forgets one phone, and stops trusting it.
    ///
    /// The other phones and their pinned certificates are left alone.
    public func unpair(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        if let link = peer?.link {
            let packet = NetworkPacket(type: .pair, body: ["pair": .bool(false)])
            link.send(packet)
        }
        revokeTrust(for: deviceId, mode: .unpair)
    }

    /// Ends one phone's trust relationship.
    ///
    /// This is the shared path for a local removal, a phone that takes back
    /// its trust, and a trusted phone that asks to pair again. The old payload
    /// work is cancelled, the phone's certificate is removed, and the trust
    /// epoch changes before the app is told that the relationship ended.
    @discardableResult
    private func revokeTrust(
        for deviceId: String,
        mode: TrustRevocationMode
    ) -> UUID {
        // Persisted trust is removed before the in-memory lifecycle changes.
        // A link that identifies itself in this window must not be able to
        // read the old certificate and restore the relationship by itself.
        let trustRemoved = certificateStore.removePinnedCertificate(for: deviceId)
        if trustRemoved == false {
            DebugLog.write("[CKonnekt] could not durably revoke the trust for \(deviceId)")
        }

        let (links, epoch) = lock.withLock { () -> ([PeerLink], UUID) in
            guard let peer = peers[deviceId] else {
                let epoch = trustEpochs[deviceId] ?? UUID()
                trustEpochs[deviceId] = epoch
                return ([], epoch)
            }

            peer.generation = UUID()
            peer.device.isPaired = false
            peer.hasRevokedTrust = true
            peer.didAskForNotifications = false
            peer.retry?.cancel()
            peer.pairingTimeout?.cancel()
            peer.retry = nil
            peer.pairingTimeout = nil
            peer.pendingPairPacket = nil

            let epoch = rotateTrustEpochLocked(for: peer)
            peer.pairing.markUntrusted(
                preservingNegotiation: mode == .replace
            )

            var links: [PeerLink] = []
            if let pending = peer.pendingLink {
                links.append(pending)
                peer.pendingLink = nil
            }
            if mode == .unpair {
                if let link = peer.link {
                    links.append(link)
                    peer.link = nil
                }
                peer.device.status = .offline
            }

            // A phone can have opened a link and sent its plaintext identity
            // without finishing the secure handshake. Close that link too,
            // when it already names this phone.
            let unidentifiedKeys = unidentifiedLinks
                .filter { $0.value.deviceId == deviceId }
                .map(\.key)
            for key in unidentifiedKeys {
                guard let unidentified = unidentifiedLinks.removeValue(forKey: key) else {
                    continue
                }
                links.append(unidentified)
            }

            for link in links {
                let key = ObjectIdentifier(link)
                linkAdmissions.removeValue(forKey: key)
                linkTrustEpochs.removeValue(forKey: key)
            }
            return (links, epoch)
        }

        // Trust is already invalid when the old tasks are canceled. A task
        // that was between its cancellation check and its metadata send can
        // therefore no longer pass the epoch check.
        cancelPayloadOperations(for: deviceId)
        for link in links { link.close() }
        if mode != .replace {
            // A replacement request reports the old relationship's cleanup in
            // the pair-requested event itself. A separate revocation event
            // could arrive after that request and clear the new approval.
            onEvent(.trustRevoked(deviceId: deviceId, trustEpoch: epoch))
        }
        publishDevices()
        return epoch
    }

    /// Starts a new trust lifecycle for one phone.
    ///
    /// The caller holds the manager lock. The current link is moved to the
    /// new boundary so it can carry the new pairing request. Other links
    /// stay on their old boundary and become stale.
    private func rotateTrustEpochLocked(for peer: Peer) -> UUID {
        nextLifecycleSerial &+= 1
        let epoch = UUID()
        peer.trustEpoch = epoch
        peer.trustSerial = nextLifecycleSerial
        trustEpochs[peer.device.id] = epoch
        if let link = peer.link {
            let key = ObjectIdentifier(link)
            linkAdmissions[key] = peer.trustSerial
            linkTrustEpochs[key] = epoch
        }
        return epoch
    }

    /// Sends a packet to a phone.
    ///
    /// The packet is dropped when the link is not ready. A link that is still
    /// handshaking would put the bytes on the wire in the clear.
    ///
    /// The outcome says whether the packet went out, so the app can tell the
    /// user when a text never left the Mac.
    @discardableResult
    public func send(_ packet: NetworkPacket, to deviceId: String) -> SendOutcome {
        send(packet, to: deviceId, trustEpoch: nil)
    }

    /// Sends a packet that belongs to one trust lifecycle.
    ///
    /// A payload operation keeps the epoch it started with. If the phone is
    /// unpaired and paired again while the operation is still winding down,
    /// the old operation cannot send anything into the new relationship.
    private func send(
        _ packet: NetworkPacket,
        to deviceId: String,
        trustEpoch expectedEpoch: UUID?
    ) -> SendOutcome {
        guard let peer = lock.withLock({ peers[deviceId] }) else {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the phone \(deviceId) is not known")
            return .noPhone
        }
        // The connection manager owns trust. A discovered or unknown phone
        // may ask to pair, but it never receives app data.
        guard peer.device.isPaired else {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the phone \(deviceId) is not paired")
            return .notPaired
        }
        if let expectedEpoch, peer.trustEpoch != expectedEpoch {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the phone \(deviceId) has a new trust epoch")
            return .notPaired
        }
        // The phone says which packet types it takes, in its identity packet.
        // The other KDE Connect apps refuse to send a type the other side did
        // not list, so a message the phone cannot read never goes out.
        // A phone that has not said yet is given the benefit of the doubt,
        // because the identity packet may still be on its way.
        if packet.isProtocolPacket == false,
           peer.hasAdvertisedCapabilities,
           peer.device.incomingCapabilities.contains(packet.type) == false {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the phone \(deviceId) does not take that packet")
            return .notSupported
        }
        guard let link = peer.link, link.state == .ready else {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the link to \(deviceId) is not ready")
            return .linkNotReady
        }
        guard link.send(packet) else { return .linkNotReady }
        return .sent
    }

    /// Locates the phone, so it can be found in the room.
    ///
    /// The phone rings and shows its own Found it banner, and that banner is
    /// what silences it again.
    public func locate(deviceId: String) {
        send(NetworkPacket(type: .findMyPhone), to: deviceId)
    }

    /// Asks the phone to mute its ringer.
    ///
    /// The stock Android telephony plugin accepts an empty
    /// `kdeconnect.telephony.request_mute` packet.
    @discardableResult
    public func muteRinger(deviceId: String) -> SendOutcome {
        send(TelephonyRequests.muteRinger(), to: deviceId)
    }

    /// Sends a reply to an alert on the phone.
    ///
    /// The reply id is the one the phone put in the alert.
    public func reply(to deviceId: String, replyId: String, message: String) {
        send(NotificationRequests.reply(replyId: replyId, message: message), to: deviceId)
    }

    /// Triggers one of the actions the phone offered on an alert.
    ///
    /// The phone looks the action up by its title, so the title is what
    /// goes over the wire.
    public func trigger(action: String, notificationId: String, on deviceId: String) {
        send(
            NotificationRequests.action(notificationId: notificationId, title: action),
            to: deviceId
        )
    }

    /// Takes an alert away on the phone.
    public func clearNotification(notificationId: String, on deviceId: String) {
        send(NotificationRequests.clear(notificationId: notificationId), to: deviceId)
    }

    /// Asks the phone for the alerts it is showing right now.
    ///
    /// The request starts a fresh snapshot. The app retires alerts it kept
    /// from before unless the phone sends them again as part of the answer.
    @discardableResult
    public func requestNotifications(from deviceId: String) -> SendOutcome {
        guard let peer = lock.withLock({ peers[deviceId] }) else { return .noPhone }
        guard peer.device.isPaired else { return .notPaired }
        guard let link = peer.link, link.state == .ready else { return .linkNotReady }

        // The time is taken before the request goes out. An answer can arrive
        // before the app handles this event, so the time lets the app tell
        // which rows belong to the new snapshot.
        let requestedAt = Date()
        let trustEpoch = peer.trustEpoch
        let outcome = send(
            NotificationRequests.currentAlerts(),
            to: deviceId,
            trustEpoch: trustEpoch
        )
        guard outcome.isSent else { return outcome }

        lock.withLock { peer.didAskForNotifications = true }
        onEvent(.notificationRefreshRequested(
            deviceId: deviceId,
            requestedAt: requestedAt,
            trustEpoch: trustEpoch
        ))
        return .sent
    }

    // MARK: - Files

    /// Sends a file to a phone.
    ///
    /// The bytes travel over a second TLS socket on a port of their own. The
    /// packet tells the phone which port to come to.
    public func sendFile(at url: URL, transferId: String, to deviceId: String) -> SendOutcome {
        guard let peer = lock.withLock({ peers[deviceId] }) else { return .noPhone }
        guard peer.device.isPaired else { return .notPaired }
        guard lock.withLock({ peers[deviceId]?.link?.state == .ready }) else {
            return .linkNotReady
        }

        guard let admission = beginPayloadOperation(
            for: deviceId,
            transferId: transferId
        ) else {
            return .notPaired
        }
        let operationId = admission.operationId
        let trustEpoch = admission.trustEpoch
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishPayloadOperation(operationId: operationId, for: deviceId) }
            do {
                try Task.checkCancellation()
                // The file stays on the disk. It is read in pieces as it goes
                // out, so a large file never asks the Mac for its size in
                // memory.
                let size = try fileSize(of: url)
                try Task.checkCancellation()
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let payload = try await PayloadTransfer.startSending(
                    source: .file(url: url, size: size),
                    deviceId: deviceId,
                    tls: tls,
                    pinnedCertificate: pinned,
                    group: self.group
                ) { sent in
                    self.onEvent(.transferProgress(
                        deviceId: deviceId,
                        transferId: transferId,
                        sent: sent,
                        total: size,
                        trustEpoch: trustEpoch
                    ))
                }
                if Task.isCancelled {
                    payload.cancel()
                    throw CancellationError()
                }
                let metadata = ShareRequest.file(
                    filename: url.lastPathComponent,
                    size: size,
                    port: payload.port
                )
                try Task.checkCancellation()
                let outcome = self.send(
                    metadata,
                    to: deviceId,
                    trustEpoch: trustEpoch
                )
                guard outcome.isSent else {
                    payload.cancel()
                    throw LinkError.transport(
                        outcome.reason ?? "The phone did not accept the file request."
                    )
                }
                try await withTaskCancellationHandler {
                    try await payload.finished.get()
                } onCancel: {
                    payload.cancel()
                }
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: true,
                    message: "",
                    trustEpoch: trustEpoch
                ))
            } catch {
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: false,
                    message: error.localizedDescription,
                    trustEpoch: trustEpoch
                ))
            }
        }
        attachPayloadTask(task, operationId: operationId, for: deviceId)
        return .sent
    }

    /// Sends an image from the Mac clipboard to a phone.
    ///
    /// The bytes travel over a second TLS socket, the same way a shared
    /// file does. The packet names the file and the port to come to.
    public func sendClipboardFile(
        data: Data,
        filename: String,
        transferId: String,
        to deviceId: String
    ) -> SendOutcome {
        guard let peer = lock.withLock({ peers[deviceId] }) else { return .noPhone }
        guard peer.device.isPaired else { return .notPaired }
        guard lock.withLock({ peers[deviceId]?.link?.state == .ready }) else {
            return .linkNotReady
        }

        guard let admission = beginPayloadOperation(
            for: deviceId,
            transferId: transferId
        ) else {
            return .notPaired
        }
        let operationId = admission.operationId
        let trustEpoch = admission.trustEpoch
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishPayloadOperation(operationId: operationId, for: deviceId) }
            do {
                try Task.checkCancellation()
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let payload = try await PayloadTransfer.startSending(
                    data: data,
                    deviceId: deviceId,
                    tls: tls,
                    pinnedCertificate: pinned,
                    group: self.group
                ) { sent in
                    self.onEvent(.transferProgress(
                        deviceId: deviceId,
                        transferId: transferId,
                        sent: sent,
                        total: data.count,
                        trustEpoch: trustEpoch
                    ))
                }
                if Task.isCancelled {
                    payload.cancel()
                    throw CancellationError()
                }
                let metadata = ClipboardPackets.file(
                    filename: filename,
                    size: data.count,
                    port: payload.port
                )
                try Task.checkCancellation()
                let outcome = self.send(
                    metadata,
                    to: deviceId,
                    trustEpoch: trustEpoch
                )
                guard outcome.isSent else {
                    payload.cancel()
                    throw LinkError.transport(
                        outcome.reason ?? "The phone did not accept the clipboard image."
                    )
                }
                try await withTaskCancellationHandler {
                    try await payload.finished.get()
                } onCancel: {
                    payload.cancel()
                }
                DebugLog.write("[CKonnekt] the clipboard image is away")
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: true,
                    message: "",
                    trustEpoch: trustEpoch
                ))
            } catch {
                DebugLog.write("[CKonnekt] the clipboard image did not get there: \(error)")
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: false,
                    message: error.localizedDescription,
                    trustEpoch: trustEpoch
                ))
            }
        }
        attachPayloadTask(task, operationId: operationId, for: deviceId)
        return .sent
    }

    /// Runs one payload operation that can be canceled with its phone.
    private func startPayloadTask(
        for deviceId: String,
        transferId: String? = nil,
        expectedTrustEpoch: UUID? = nil,
        operation: @escaping @Sendable (UUID) async -> Void
    ) {
        guard let admission = beginPayloadOperation(
            for: deviceId,
            transferId: transferId,
            expectedTrustEpoch: expectedTrustEpoch
        ) else { return }
        let operationId = admission.operationId
        let trustEpoch = admission.trustEpoch
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishPayloadOperation(operationId: operationId, for: deviceId) }
            await operation(trustEpoch)
        }
        attachPayloadTask(task, operationId: operationId, for: deviceId)
    }

    /// The addresses a payload socket is opened to.
    ///
    /// The stock desktop client connects to the address of the phone on the
    /// link it already has, and not to a name. A name has to be looked up
    /// first, and the phone waits only ten seconds for the bytes. The link's
    /// own address comes first, the address the phone was heard at comes
    /// next, and the phone's name is the last try.
    private func payloadHosts(for deviceId: String) -> [String] {
        lock.withLock {
            let linkAddress = peers[deviceId]?.link?.remoteHost
            let device = peers[deviceId]?.device
            var hosts: [String] = []
            // A link-local IPv6 address needs a scope, and it cannot be used
            // here. The name is used for that one.
            if let linkAddress, linkAddress.isEmpty == false, linkAddress.contains(":") == false {
                hosts.append(linkAddress)
            }
            // The address the phone was heard at is where the phone is now.
            if let host = device?.host,
               host.isEmpty == false,
               PlainAddress.address(of: host) != nil,
               hosts.contains(host) == false
            {
                hosts.append(host)
            }
            // The name is the way back to a phone that has moved. It is
            // looked up when it is tried.
            if let host = device?.host,
               host.isEmpty == false,
               PlainAddress.address(of: host) == nil,
               hosts.contains(host) == false
            {
                hosts.append(host)
            }
            if let name = device?.hostName,
               name.isEmpty == false,
               hosts.contains(name) == false
            {
                hosts.append(name)
            }
            return hosts
        }
    }

    /// Takes the app icon that came with a phone notification.
    ///
    /// The PNG travels over the payload socket named by the notification
    /// packet. The phone keeps the socket open for a short time, waiting for
    /// this connection.
    public func receiveNotificationIcon(
        packet: NetworkPacket,
        from deviceId: String,
        trustEpoch expectedEpoch: UUID
    ) {
        let notificationId = packet.string("id") ?? ""
        let hash = packet.string("payloadHash") ?? ""
        startPayloadTask(
            for: deviceId,
            expectedTrustEpoch: expectedEpoch
        ) { [weak self] trustEpoch in
            guard let self else { return }
            do {
                guard NotificationIconPayload.normalizedHash(hash) != nil else {
                    throw LinkError.transport("The phone sent an invalid notification icon hash.")
                }
                guard let portNumber = packet.payloadTransferInfo?["port"]?.numberValue,
                      let port = UInt16(exactly: portNumber),
                      let size = packet.payloadSize,
                      size > 0,
                      size <= 4 * 1024 * 1024
                else {
                    throw LinkError.transport("The phone did not send a usable notification icon.")
                }
                let hosts = self.payloadHosts(for: deviceId)
                guard hosts.isEmpty == false else {
                    throw LinkError.transport("The phone's address is not known.")
                }
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let folder = FileManager.default.temporaryDirectory
                    .appending(path: "CKonnekt", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appending(path: ".notification-icon-\(UUID().uuidString).payload")
                defer { try? FileManager.default.removeItem(at: file) }
                try await PayloadTransfer.receive(
                    from: hosts,
                    port: port,
                    size: size,
                    deviceId: deviceId,
                    tls: tls,
                    pinnedCertificate: pinned,
                    group: self.group,
                    to: file
                ) { _ in }
                let data = try Data(contentsOf: file)
                self.onEvent(.notificationIcon(
                    deviceId: deviceId,
                    notificationId: notificationId,
                    hash: hash,
                    data: data,
                    trustEpoch: trustEpoch
                ))
            } catch {
                DebugLog.write("[CKonnekt] the notification icon did not arrive: \(error)")
                self.onEvent(.notificationIconUnavailable(
                    deviceId: deviceId,
                    notificationId: notificationId,
                    hash: hash,
                    trustEpoch: trustEpoch
                ))
            }
        }
    }

    /// Takes an image the phone sent for the clipboard.
    ///
    /// The bytes travel over a second TLS socket, the same way a shared
    /// file does. The image lands on the Mac clipboard when it is whole.
    public func receiveClipboardFile(
        packet: NetworkPacket,
        from deviceId: String,
        trustEpoch expectedEpoch: UUID
    ) {
        startPayloadTask(
            for: deviceId,
            expectedTrustEpoch: expectedEpoch
        ) { [weak self] trustEpoch in
            guard let self else { return }
            do {
                guard let port = packet.payloadTransferInfo?["port"]?.numberValue.map({ UInt16($0) }),
                      let size = packet.payloadSize
                else {
                    throw LinkError.transport("The phone did not say where the image is.")
                }
                let hosts = self.payloadHosts(for: deviceId)
                guard hosts.isEmpty == false else {
                    throw LinkError.transport("The phone's address is not known.")
                }
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let folder = FileManager.default.temporaryDirectory
                    .appending(path: "CKonnekt", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let filename = TransferFilename.safe(packet.string("filename") ?? "clipboard.png")
                // The clipboard payload is temporary. Give every receive its
                // own path so two phones sending "image.png" cannot read or
                // remove each other's bytes.
                let file = folder.appending(path: ".\(UUID().uuidString)-\(filename)")
                try await PayloadTransfer.receive(
                    from: hosts,
                    port: port,
                    size: size,
                    deviceId: deviceId,
                    tls: tls,
                    pinnedCertificate: pinned,
                    group: self.group,
                    to: file
                ) { _ in }
                let data = try Data(contentsOf: file)
                try? FileManager.default.removeItem(at: file)
                self.onEvent(.clipboardImage(
                    deviceId: deviceId,
                    filename: filename,
                    data: data,
                    trustEpoch: trustEpoch
                ))
            } catch {
                DebugLog.write("[CKonnekt] the clipboard image did not arrive: \(error)")
            }
        }
    }

    /// Takes the full file attached to a message.
    ///
    /// The phone sends the routing information in the packet. The bytes
    /// travel over a second TLS socket, the same way a shared file does.
    public func receiveSmsAttachment(
        packet: NetworkPacket,
        from deviceId: String,
        trustEpoch expectedEpoch: UUID
    ) {
        startPayloadTask(
            for: deviceId,
            expectedTrustEpoch: expectedEpoch
        ) { [weak self] trustEpoch in
            guard let self else { return }
            do {
                guard let port = packet.payloadTransferInfo?["port"]?.numberValue.map({ UInt16($0) }),
                      let size = packet.payloadSize
                else {
                    throw LinkError.transport("The phone did not say where the attachment is.")
                }
                let identifier = packet.string("filename") ?? ""
                let hosts = self.payloadHosts(for: deviceId)
                guard hosts.isEmpty == false else {
                    throw LinkError.transport("The phone's address is not known.")
                }
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let folder = FileManager.default.temporaryDirectory
                    .appending(path: "CKonnekt", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appending(path: ".sms-attachment-\(UUID().uuidString).payload")
                try await PayloadTransfer.receive(
                    from: hosts,
                    port: port,
                    size: size,
                    deviceId: deviceId,
                    tls: tls,
                    pinnedCertificate: pinned,
                    group: self.group,
                    to: file
                ) { _ in }
                let data = try Data(contentsOf: file)
                try? FileManager.default.removeItem(at: file)
                self.onEvent(.smsAttachment(
                    deviceId: deviceId,
                    uniqueIdentifier: identifier,
                    data: data,
                    trustEpoch: trustEpoch
                ))
            } catch {
                DebugLog.write("[CKonnekt] the message attachment did not arrive: \(error)")
            }
        }
    }

    /// Takes a file the phone is sending.
    ///
    /// The phone listens on a port and the bytes come from there. The file
    /// lands in `folder`.
    public func receiveFile(
        request: ShareRequest,
        transferId: String,
        from deviceId: String,
        to folder: URL,
        trustEpoch expectedEpoch: UUID
    ) {
        startPayloadTask(
            for: deviceId,
            transferId: transferId,
            expectedTrustEpoch: expectedEpoch
        ) { [weak self] trustEpoch in
            guard let self else { return }
            do {
                guard let port = request.port, let size = request.size else {
                    throw LinkError.transport("The phone did not say where the file is.")
                }
                let hosts = self.payloadHosts(for: deviceId)
                guard hosts.isEmpty == false else {
                    throw LinkError.transport("The phone's address is not known.")
                }
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let name = TransferFilename.unique(TransferFilename.safe(request.filename), in: folder)
                let file = folder.appending(path: name)
                try await PayloadTransfer.receive(
                    from: hosts,
                    port: port,
                    size: size,
                    deviceId: deviceId,
                    tls: tls,
                    pinnedCertificate: pinned,
                    group: self.group,
                    to: file
                ) { received in
                    self.onEvent(.transferProgress(
                        deviceId: deviceId,
                        transferId: transferId,
                        sent: received,
                        total: size,
                        trustEpoch: trustEpoch
                    ))
                }
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: true,
                    message: file.path,
                    trustEpoch: trustEpoch
                ))
            } catch {
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: false,
                    message: error.localizedDescription,
                    trustEpoch: trustEpoch
                ))
            }
        }
    }

    // MARK: - Events from the network

    func handle(providerEvent event: LinkProvider.Event) {
        switch event {
        case .listening:
            break
        case .link(let link, let deviceId):
            // Every link gets a boundary when it enters the manager. If the
            // phone identifies itself after its trust relationship has been
            // replaced, the old boundary is older than the current trust and
            // the link is closed instead of becoming live.
            lock.withLock {
                nextLifecycleSerial &+= 1
                let key = ObjectIdentifier(link)
                linkAdmissions[key] = nextLifecycleSerial
                linkTrustEpochs.removeValue(forKey: key)
            }
            // The phone opened the connection to us. We learn its id from
            // the identity packet it sends. When we opened the connection,
            // the id is already known, but the link is not the one we talk
            // over until the phone has said who it is. It waits as the
            // pending link, because the phone may open a connection to us at
            // the same time.
            guard let deviceId else {
                lock.withLock {
                    unidentifiedLinks[ObjectIdentifier(link)] = link
                }
                return
            }
            lock.withLock { peers[deviceId]?.pendingLink = link }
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
            onEvent(.discoveryFailed(error))
        }
    }

    private func handle(udpEvent event: UdpDiscovery.Event) {
        switch event {
        case .found(let device):
            deviceFound(device)
        case .failure(let error):
            onEvent(.discoveryFailed(error))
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
    func deviceFound(_ found: DiscoveredDevice) {
        // The test suite advertises a peer on the real network, the way a
        // phone does, because the discovery path is what the test is about.
        // That peer is not a device, and the app does not list it.
        guard found.name != LanProtocol.testPeerName else { return }
        // What the Mac does with the phone. The stale links are closed after
        // the lock is let go, because closing a link calls back into the
        // manager.
        var staleLink: PeerLink?
        var stalePending: PeerLink?
        let action = lock.withLock { () -> CallRule.Decision in
            if let peer = peers[found.id] {
                // We already know it. The address may have changed.
                let oldHost = peer.device.host
                let oldPort = peer.device.port
                // The name the phone announces is kept next to the address.
                // The address goes stale when the phone's WiFi flaps, and
                // the name does not, so the name is the way back to a phone
                // that has moved.
                if found.hostName.isEmpty == false {
                    peer.device.hostName = found.hostName
                }
                // A sighting without an address does not throw away the one
                // we know. The phone's mDNS record is stale now and then,
                // and the address we have is still good.
                if found.host.isEmpty == false {
                    // A plain address is worth more than a name. A name can
                    // stand for several addresses, and looking it up costs
                    // the network seconds. The address is where the phone is.
                    if PlainAddress.address(of: found.host) != nil
                        || PlainAddress.address(of: peer.device.host) == nil
                    {
                        peer.device.host = found.host
                        peer.device.port = found.port
                    }
                }
                peer.device.name = found.name.isEmpty ? peer.device.name : found.name
                peer.device.type = found.type == "unknown" ? peer.device.type : found.type
                peer.device.protocolVersion = found.protocolVersion
                // The device was just seen, so it is on the network. The
                // time matters: a device that stops announcing itself is
                // gone, and a device that keeps announcing itself is not.
                peer.device.lastSeen = Date()

                let addressChanged = oldHost != peer.device.host || oldPort != peer.device.port
                // The phone is heard while it is not connected. The
                // reference clients call a device they hear from, and the
                // call is rate limited, so a phone that announces itself
                // every few seconds is not called every few seconds.
                let decision = CallRule.decision(peer: CallRule.Peer(
                    host: peer.device.host,
                    port: peer.device.port,
                    addressChanged: addressChanged,
                    isPaired: peer.device.isPaired,
                    hasLink: peer.link != nil,
                    linkHost: peer.link?.remoteHost,
                    hasPendingLink: peer.pendingLink != nil,
                    pendingHost: peer.pendingLink?.remoteHost,
                    lastCallAt: peer.lastCallAt
                ))
                switch decision {
                case .replaceLink:
                    // The connection in use reaches an address the phone
                    // has left. It is given up, and the phone is called at
                    // the address it was heard at.
                    staleLink = peer.link
                    peer.link = nil
                    peer.didAskForNotifications = false
                    peer.device.status = .connecting
                case .replacePending:
                    // The connection on its way reaches an address the
                    // phone has left. It is of no use, and it must not keep
                    // the phone from being called at the right address.
                    stalePending = peer.pendingLink
                    peer.pendingLink = nil
                case .replaceBoth:
                    staleLink = peer.link
                    stalePending = peer.pendingLink
                    peer.link = nil
                    peer.pendingLink = nil
                    peer.didAskForNotifications = false
                    peer.device.status = .connecting
                case .call, .wait:
                    break
                }
                return decision
            }

            let isPaired = certificateStore.pinnedCertificate(for: found.id) != nil
            let trustEpoch = trustEpochs[found.id] ?? UUID()
            trustEpochs[found.id] = trustEpoch
            let device = Device(
                id: found.id,
                name: found.name,
                // A peer that has not said what it is stays unknown. Calling
                // it a phone would be a guess, and a guess is what put a
                // computer's card on the phone's shelf.
                type: found.type,
                host: found.host,
                port: found.port,
                hostName: found.hostName,
                protocolVersion: found.protocolVersion,
                status: .discovered,
                isPaired: isPaired,
                lastSeen: Date()
            )
            peers[found.id] = Peer(device: device, trustEpoch: trustEpoch)
            // A phone without an address is still worth listing. The
            // address arrives later, or the phone opens a connection to this
            // Mac, which carries the address with it.
            return found.host.isEmpty ? .wait : .call
        }

        publishDevices()
        if let staleLink {
            DebugLog.write("[CKonnekt] the phone moved: the old link is closed")
            staleLink.close()
        }
        if let stalePending {
            DebugLog.write("[CKonnekt] the phone moved: the old call is given up")
            stalePending.close()
        }
        switch action {
        case .call, .replaceLink, .replacePending, .replaceBoth:
            call(found.id)
        case .wait:
            break
        }
    }

    /// Calls a phone at the address the Mac knows.
    ///
    /// The address the Mac knows is the one the phone was heard at, and it
    /// is a plain address whenever the phone announced itself over the
    /// broadcast. The name the phone announces is the second try, because
    /// the phone's address changes when its WiFi flaps and the name does
    /// not. The reference clients connect to the address they heard as well.
    private func call(_ deviceId: String) {
        let target = lock.withLock { () -> DiscoveredDevice? in
            guard let peer = peers[deviceId] else { return nil }
            guard peer.device.host.isEmpty == false else { return nil }
            return DiscoveredDevice(
                id: peer.device.id,
                name: peer.device.name,
                type: peer.device.type,
                protocolVersion: peer.device.protocolVersion,
                host: peer.device.host,
                port: peer.device.port,
                hostName: peer.device.hostName
            )
        }
        guard let target else { return }
        connect(to: target)
    }

    /// Tells a phone where this Mac is, after a call to it failed.
    ///
    /// The stock desktop client sends its identity datagram back to the peer
    /// when a connection to it fails, so the peer can open a connection to
    /// the Mac instead of waiting to be called. The datagram goes to that
    /// one phone, so the rest of the network is left alone.
    private func tellThePhoneWhereThisMacIs(_ found: DiscoveredDevice) {
        // A name is of no use here. The packet has to go to an address.
        guard PlainAddress.address(of: found.host) != nil else { return }
        let udp = lock.withLock { udpDiscovery }
        udp?.sendIdentity(to: found.host, port: found.port)
    }

    /// A phone left the network.
    private func deviceLost(_ id: String) {
        // The phone may still be reachable over the other path, so the link
        // decides. A live link keeps its address, because the link is what
        // the phone talks over. Only an idle phone forgets where it was.
        lock.withLock {
            guard let peer = peers[id] else { return }
            guard peer.link == nil else { return }
            peer.device.host = ""
        }
        publishDevices()
    }

    /// Makes a link to a phone.
    private func connect(to found: DiscoveredDevice) {
        guard let provider = lock.withLock({ linkProvider }) else { return }

        let generation = lock.withLock { () -> UUID? in
            guard let peer = peers[found.id] else { return nil }
            peer.device.status = .connecting
            peer.lastCallAt = Date()
            return peer.generation
        }
        guard let generation else { return }
        publishDevices()

        // The address the phone was heard at comes first. The name comes
        // second, because the phone's address changes when its WiFi flaps
        // and the name does not. The name is looked up when it is tried, so
        // it gives the address the phone has now.
        let hosts = found.hosts

        Task { [weak self] in
            guard let self else { return }
            do {
                let link = try await provider.connect(
                    hosts: hosts,
                    port: found.port,
                    deviceId: found.id
                )
                // The link is not the one we talk to until the phone has
                // told us who it is. Until then it waits, because the phone
                // may open a connection to us at the same time.
                //
                // If the phone was removed while the connection was being
                // made, this link must not stay alive. The generation token
                // also rejects a link that belongs to an older lifecycle of
                // a phone that was removed and found again.
                let accepted = self.lock.withLock { () -> Bool in
                    guard let peer = self.peers[found.id],
                          peer.generation == generation
                    else { return false }
                    peer.pendingLink = link
                    return true
                }
                if accepted == false {
                    DebugLog.write(
                        "[CKonnekt] closed a link for the removed phone \(found.id)"
                    )
                    link.close()
                }
            } catch {
                let stillCurrent = self.lock.withLock { () -> Bool in
                    guard let peer = self.peers[found.id],
                          peer.generation == generation
                    else { return false }
                    peer.device.status = .offline
                    return true
                }
                guard stillCurrent else { return }
                // The stock desktop client tells the device where this Mac
                // is when a connection to it fails, so the device can open a
                // connection to the Mac instead of waiting to be called.
                self.tellThePhoneWhereThisMacIs(found)
                self.publishDevices()
                self.scheduleRetry(for: found.id)
            }
        }
    }

    /// The phone told us who it is.
    func identityArrived(_ identity: DeviceIdentity, on link: PeerLink) {
        _ = lock.withLock {
            unidentifiedLinks.removeValue(forKey: ObjectIdentifier(link))
        }

        // The stale-link check and the link adoption happen under one lock.
        // Otherwise a trust rotation could land between the two decisions and
        // an old link could be adopted into the new relationship.
        let result = lock.withLock { () -> (isStale: Bool, stale: PeerLink?, kept: PeerLink?, stalePending: PeerLink?) in
            let key = ObjectIdentifier(link)
            let admissionSerial = linkAdmissions[key] ?? 0

            if let peer = peers[identity.id],
               peer.trustSerial > 0,
               admissionSerial < peer.trustSerial
            {
                if peer.pendingLink === link {
                    peer.pendingLink = nil
                }
                linkAdmissions.removeValue(forKey: key)
                linkTrustEpochs.removeValue(forKey: key)
                return (true, nil, nil, nil)
            }

            // The phone may have opened a connection to us while we were
            // opening one to it. The phone keeps the connection whose identity
            // arrived last, and our identity goes out right after our
            // handshake is done. The connection whose handshake finished last
            // is therefore the one the phone keeps, and it is the one this
            // side keeps too. Both sides end up on the same connection, and
            // the other one is closed.
            var stale: PeerLink?
            var kept: PeerLink?
            var stalePending: PeerLink?
            var linkChanged = false
            if let peer = peers[identity.id] {
                if peer.pendingLink === link {
                    peer.pendingLink = nil
                } else if let pending = peer.pendingLink {
                    // Another link is the one we talk over now. The pending
                    // one is of no use, and it must not keep the phone from
                    // being called again.
                    stalePending = pending
                    peer.pendingLink = nil
                }

                if let current = peer.link, current !== link {
                    if LinkChoice.replaces(
                        current: current.handshakeCompletedAt,
                        newcomer: link.handshakeCompletedAt
                    ) {
                        stale = current
                        kept = link
                        peer.link = link
                        linkChanged = true
                    } else {
                        // The connection we already talk over is the newer
                        // one, so the phone is on it as well.
                        stale = link
                        kept = current
                    }
                } else {
                    kept = link
                    linkChanged = peer.link.map { $0 !== link } ?? true
                    peer.link = link
                }
                if linkChanged {
                    peer.didAskForNotifications = false
                }

                peer.device.name = identity.name
                peer.device.type = identity.type.rawValue
                peer.device.status = .connected
                peer.device.lastSeen = Date()
                let wasPaired = peer.device.isPaired
                // A revoked lifecycle never restores itself from an old
                // certificate. Only a newly approved pairing may do that.
                peer.device.isPaired = peer.hasRevokedTrust == false
                    && certificateStore.pinnedCertificate(for: identity.id) != nil
                if wasPaired == false, peer.device.isPaired {
                    peer.pairing.markTrusted()
                }
                peer.device.incomingCapabilities = identity.incomingCapabilities
                peer.device.outgoingCapabilities = identity.outgoingCapabilities
                peer.device.hasAdvertisedCapabilities = true
                peer.hasAdvertisedCapabilities = true

                if peer.device.isPaired {
                    linkTrustEpochs[key] = peer.trustEpoch
                    if peer.trustSerial == 0 {
                        peer.trustSerial = admissionSerial
                    } else if kept === link, admissionSerial > peer.trustSerial {
                        peer.trustSerial = admissionSerial
                    }
                } else {
                    linkTrustEpochs.removeValue(forKey: key)
                }
            } else {
                // A phone we did not find yet, for example one that connected
                // to us on its own.
                let isPaired = certificateStore.pinnedCertificate(for: identity.id) != nil
                let trustEpoch = trustEpochs[identity.id] ?? UUID()
                trustEpochs[identity.id] = trustEpoch
                let device = Device(
                    id: identity.id,
                    name: identity.name,
                    type: identity.type.rawValue,
                    host: link.remoteHost ?? "",
                    status: .connected,
                    isPaired: isPaired,
                    lastSeen: Date(),
                    incomingCapabilities: identity.incomingCapabilities,
                    outgoingCapabilities: identity.outgoingCapabilities,
                    hasAdvertisedCapabilities: true
                )
                // A certificate restored at launch belongs to the link that is
                // identifying itself now. Its boundary is this link's
                // admission, so an older link cannot claim that trust later.
                let peer = Peer(
                    device: device,
                    trustEpoch: trustEpoch,
                    trustSerial: isPaired ? admissionSerial : 0
                )
                peer.link = link
                kept = link
                peers[identity.id] = peer
                peer.hasAdvertisedCapabilities = true
                if isPaired {
                    linkTrustEpochs[key] = trustEpoch
                }
            }
            peers[identity.id]?.attempt = 0
            return (false, stale, kept, stalePending)
        }

        if result.isStale {
            DebugLog.write("[CKonnekt] closed a stale link from \(identity.id)")
            link.close()
            return
        }
        publishDevices()

        // The link that was opened but never said who it was is closed now
        // that another link is the one we talk over.
        if let stalePending = result.stalePending {
            stalePending.close()
        }

        // The connection that was not kept is closed now that the one that
        // is kept is in place. The phone does the same on its side.
        DebugLog.write(
            "[CKonnekt] identity for \(identity.id): kept \(Self.describe(result.kept)) closing \(Self.describe(result.stale))"
        )
        if let stale = result.stale {
            lock.withLock {
                let key = ObjectIdentifier(stale)
                linkAdmissions.removeValue(forKey: key)
                linkTrustEpochs.removeValue(forKey: key)
            }
            stale.close()
        }
    }

    /// A short description of a link, for the debug log.
    ///
    /// The role says which side opened the connection, and the address says
    /// which one it is when both sides opened one.
    private static func describe(_ link: PeerLink?) -> String {
        guard let link else { return "none" }
        let role = link.role == .initiator ? "out" : "in"
        return "\(role)@\(link.remoteHost ?? "?")"
    }
    /// The link changed state.
    private func handle(state: PeerLink.State, on link: PeerLink) {
        DebugLog.write(
            "[CKonnekt] link \(link.deviceId ?? "?") \(Self.describe(link)) state: \(state)"
        )
        switch state {
        case .ready:
            // The link can carry packets now. A pairing request that was
            // waiting for it goes out, and the phone is asked for the alerts
            // it is showing.
            guard let id = owner(of: link) else { return }
            flushPendingPairRequest(deviceId: id)
            requestNotificationsIfNeeded(from: id)
            // Tell the phone whether its keyboard controls can reach macOS.
            // Android uses this state to hide the remote keyboard when the
            // Mac has not been given Accessibility permission.
            send(
                RemoteControlPackets.keyboardState(isAvailable: remoteKeyboardAvailable()),
                to: id
            )
        case .failed(let error):
            lock.withLock {
                let key = ObjectIdentifier(link)
                linkAdmissions.removeValue(forKey: key)
                linkTrustEpochs.removeValue(forKey: key)
                unidentifiedLinks.removeValue(forKey: key)
            }
            guard let id = owner(of: link) else { return }
            // A link that never became the one we talk to does not change
            // anything. The phone may have opened a connection to us while
            // we were opening one to it, and the spare one failing must not
            // take the working one down.
            let end = endLink(link, of: id, clearsTheLink: false)
            switch end {
            case .established:
                publishDevices()
                if error != .closed { onEvent(.failure(error)) }
                scheduleRetry(for: id)
            case .pending:
                // The phone took the call and then said nothing. The Mac
                // tries again, the same way it does when the link drops.
                // When there is no other link, the phone is offline.
                if markOfflineWithoutALink(id) { publishDevices() }
                scheduleRetry(for: id)
            case .other:
                break
            }
        case .closed:
            lock.withLock {
                let key = ObjectIdentifier(link)
                linkAdmissions.removeValue(forKey: key)
                linkTrustEpochs.removeValue(forKey: key)
                unidentifiedLinks.removeValue(forKey: key)
            }
            guard let id = owner(of: link) else { return }
            let end = endLink(link, of: id, clearsTheLink: true)
            switch end {
            case .established:
                publishDevices()
                scheduleRetry(for: id)
            case .pending:
                // The phone took the call and then said nothing. The Mac
                // tries again, the same way it does when the link drops.
                if markOfflineWithoutALink(id) { publishDevices() }
                scheduleRetry(for: id)
            case .other:
                break
            }
        case .connecting, .handshaking:
            break
        }
    }

    /// What became of a link that failed or closed.
    private enum LinkEnd {
        /// The link was the one the Mac talks over.
        case established
        /// The link was on its way and is gone.
        case pending
        /// The link was not this phone's.
        case other
    }

    /// Takes a link that failed or closed out of the phone's records.
    ///
    /// The link that failed stays the one the Mac talks over until the
    /// socket is really gone, so the phone can be told about the failure
    /// over the link that is still there.
    private func endLink(_ link: PeerLink, of deviceId: String, clearsTheLink: Bool) -> LinkEnd {
        lock.withLock { () -> LinkEnd in
            guard let peer = peers[deviceId] else { return .other }
            if peer.pendingLink === link {
                peer.pendingLink = nil
                if peer.link !== link { return .pending }
            }
            guard peer.link === link else { return .other }
            peer.device.status = .offline
            peer.device.lastSeen = peer.device.lastSeen ?? Date()
            peer.didAskForNotifications = false
            if clearsTheLink { peer.link = nil }
            return .established
        }
    }

    /// Marks a phone offline when it has no link left.
    ///
    /// A phone can be connected over one link while another one fails. It is
    /// only offline when there is no link at all.
    private func markOfflineWithoutALink(_ deviceId: String) -> Bool {
        lock.withLock { () -> Bool in
            guard let peer = peers[deviceId] else { return false }
            guard peer.link == nil else { return false }
            peer.device.status = .offline
            return true
        }
    }

    /// A packet arrived from a phone.
    private func packetArrived(_ packet: NetworkPacket, on link: PeerLink) {
        guard let id = owner(of: link) else { return }
        let receivedAt = Date()
        // The type is logged, never the body. The body holds the messages,
        // the notifications, the clipboard text and the passwords that come
        // with a phone.
        DebugLog.write("[CKonnekt] packet from \(id): \(packet.type)")

        if packet.type == NetworkPacket.PacketType.pair.rawValue {
            handle(pairPacket: packet, from: id)
            return
        }

        // Only a phone whose certificate this Mac has pinned may send app
        // data. A discovered or unknown phone can still ask to pair, but it
        // cannot add messages, notifications, clipboard values, or files.
        // The link's epoch must also match the phone's current trust epoch.
        // That keeps a late packet from an old link out of a new pairing.
        let trustEpoch = lock.withLock { () -> UUID? in
            guard let peer = peers[id] else { return nil }
            let key = ObjectIdentifier(link)
            let linkEpoch = linkTrustEpochs[key]
            let admission = linkAdmissions[key] ?? 0
            guard peer.device.isPaired,
                  peer.trustEpoch == linkEpoch,
                  peer.trustSerial == 0 || admission >= peer.trustSerial
            else {
                return nil
            }
            return peer.trustEpoch
        }
        guard let trustEpoch else {
            DebugLog.write("[CKonnekt] ignored a packet from the untrusted phone \(id)")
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

        onEvent(.packet(
            deviceId: id,
            packet: packet,
            receivedAt: receivedAt,
            trustEpoch: trustEpoch
        ))
    }

    /// A pairing packet arrived.
    func handle(pairPacket packet: NetworkPacket, from id: String) {
        let peer = lock.withLock { peers[id] }
        guard let peer else { return }

        let hadTrust = lock.withLock {
            peer.device.isPaired || peer.pairing.isTrusted
        }
        let outcome = lock.withLock { peer.pairing.receive(packet) }

        switch outcome {
        case .ignore:
            break
        case .accepted:
            finishPairing(deviceId: id, result: .accepted)
        case .rejected:
            finishPairing(deviceId: id, result: .rejected)
        case .unpaired:
            // The phone took back the trust. This uses the same scoped
            // revocation path as a local Remove Phone action.
            revokeTrust(for: id, mode: .unpair)
        case .needsApproval(let replacesExistingTrust):
            // The phone may have ended its old trust in a packet that the app
            // has not handled yet. The new request still has to finalize that
            // old relationship's local work.
            let endsPreviousTrust = lock.withLock {
                replacesExistingTrust || peer.hasRevokedTrust
            }
            let epoch: UUID
            if replacesExistingTrust {
                // Android ends the old trust as soon as a trusted phone asks
                // to pair again. The request itself stays open on this link.
                epoch = revokeTrust(for: id, mode: .replace)
            } else {
                epoch = lock.withLock { rotateTrustEpochLocked(for: peer) }
            }
            let name = lock.withLock { peer.device.name }
            onEvent(.pairRequested(
                deviceId: id,
                name: name,
                replacesExistingTrust: endsPreviousTrust,
                trustEpoch: epoch
            ))
        case .clockMismatch:
            if hadTrust {
                // A trusted phone started a new pairing with a bad clock
                // check. Its old trust ends just like it does on Android.
                revokeTrust(for: id, mode: .unpair)
            }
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

        var finalResult = result
        var trustEpoch = lock.withLock { peers[deviceId]?.trustEpoch }
        if result == .accepted {
            if let peer {
                switch pinCertificate(of: peer) {
                case .pinned:
                    trustEpoch = lock.withLock { peer.trustEpoch }
                case .failed(let reason):
                    // Keep the two sides in step. The phone must not believe
                    // that this Mac kept a trust anchor it could not save.
                    peer.link?.send(
                        NetworkPacket(type: .pair, body: ["pair": .bool(false)])
                    )
                    trustEpoch = revokeTrust(for: deviceId, mode: .unpair)
                    finalResult = .failed("The phone could not be trusted: \(reason)")
                }
            } else {
                finalResult = .failed("The phone is no longer connected.")
            }
        }

        onEvent(.pairingFinished(
            deviceId: deviceId,
            result: finalResult,
            trustEpoch: trustEpoch ?? UUID()
        ))
        publishDevices()
    }

    /// Sends the pairing request that was waiting for the link.
    private func flushPendingPairRequest(deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer else { return }
        let packet = lock.withLock { () -> NetworkPacket? in
            let packet = peer.pendingPairPacket
            peer.pendingPairPacket = nil
            return packet
        }
        guard let packet, let link = peer.link, link.state == .ready else { return }
        link.send(packet)
    }

    /// Asks the phone for the alerts it is showing right now.
    ///
    /// The phone keeps its alerts, and sends them when it is asked. This is
    /// what fills the list after the app starts, and after the phone comes
    /// back. It is asked once per link, because the phone pushes the new
    /// ones as they arrive. A new link asks again, so alerts removed while
    /// the phone was away do not stay in the list.
    private func requestNotificationsIfNeeded(from deviceId: String) {
        let shouldAsk = lock.withLock { () -> Bool in
            guard let peer = peers[deviceId],
                  peer.device.isPaired,
                  peer.didAskForNotifications == false
            else {
                return false
            }
            peer.didAskForNotifications = true
            return true
        }
        guard shouldAsk else { return }

        if requestNotifications(from: deviceId).isSent == false {
            lock.withLock { peers[deviceId]?.didAskForNotifications = false }
        }
    }

    /// The phone did not answer the pairing request in time.
    private func pairingTimedOut(deviceId: String, trustEpoch: UUID) {
        let isCurrent = lock.withLock { () -> Bool in
            guard let peer = peers[deviceId], peer.trustEpoch == trustEpoch else {
                return false
            }
            peer.pairing.timeOut()
            return true
        }
        guard isCurrent else { return }
        finishPairing(deviceId: deviceId, result: .timedOut)
    }

    /// Remembers the certificate a phone showed, so the two trust each other.
    private func pinCertificate(of peer: Peer) -> TrustPinResult {
        guard let certificate = peer.link?.peerCertificate else {
            return .failed("The phone did not present a certificate.")
        }
        do {
            try establishTrust(certificate: certificate.der, for: peer.device.id)
            return .pinned
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Establishes trust for one phone after the user approved its pairing.
    ///
    /// The certificate is saved before the in-memory state changes, so the
    /// grant order is the safe one. A phone that was revoked cannot become
    /// trusted through this path without a new approval.
    func establishTrust(certificate: Data, for deviceId: String) throws {
        let expectedEpoch = lock.withLock { peers[deviceId]?.trustEpoch }
        guard expectedEpoch != nil else {
            throw LinkError.transport("The phone is no longer connected.")
        }
        try certificateStore.pin(certificate, for: deviceId)

        let didEstablish = lock.withLock { () -> Bool in
            guard let peer = peers[deviceId], peer.trustEpoch == expectedEpoch else { return false }
            peer.device.isPaired = true
            peer.pairing.markTrusted()
            peer.hasRevokedTrust = false
            peer.didAskForNotifications = false
            if let link = peer.link {
                let key = ObjectIdentifier(link)
                linkTrustEpochs[key] = peer.trustEpoch
                if peer.trustSerial == 0 {
                    peer.trustSerial = linkAdmissions[key] ?? peer.trustSerial
                }
            }
            return true
        }
        if didEstablish == false {
            // The trust lifecycle changed while the certificate was being
            // saved. The certificate is only taken back when the phone is
            // still untrusted, so a newer approval is never undone here.
            let stillUntrusted = lock.withLock { () -> Bool in
                guard let peer = peers[deviceId] else { return true }
                return peer.device.isPaired == false
            }
            if stillUntrusted {
                certificateStore.removePinnedCertificate(for: deviceId)
            }
            throw LinkError.transport("The phone is no longer connected.")
        }
    }

    // MARK: - Keeping the link alive

    /// Waits a while and tries again.
    ///
    /// The wait grows with every try, up to half a minute. After a few tries
    /// the Mac stops: a device that cannot be reached is not tried again and
    /// again for as long as the app runs. The device is heard again when it
    /// announces itself, and the user can ask for a reconnect.
    private func scheduleRetry(for deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer else { return }

        // An unpaired phone can open a connection when it wants to pair, but
        // the Mac does not keep reconnecting on its own after a removal.
        guard peer.device.isPaired else { return }

        // A link that is still up does not need a new one.
        guard peer.link == nil || peer.device.status != .connected else { return }

        // The tries are spent. The device stays offline until it comes back
        // on its own, or the user asks for a reconnect.
        guard let delay = ReconnectPolicy.delay(afterTries: peer.attempt) else {
            DebugLog.write(
                "[CKonnekt] stopped trying \(deviceId): it is offline, and the Mac waits for it"
            )
            return
        }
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
                port: device.port,
                hostName: device.hostName
            ))
        }
    }

    /// Tries a device again now.
    ///
    /// The Mac does not keep trying a device it cannot reach, so this is the
    /// way back: it starts one try, and the short burst of tries again if
    /// that try fails. It answers false when there is no address to try,
    /// which happens when the device was never seen with one.
    @discardableResult
    public func reconnect(deviceId: String) -> Bool {
        // The user is saying the network state is stale. The announce socket
        // is bound again and the search starts over, so a phone that is
        // announcing itself is heard even when the old socket had gone
        // deaf — the thing a restart of the app would have fixed.
        let (discovery, udp) = lock.withLock { () -> (PeerDiscovery?, UdpDiscovery?) in
            (self.discovery, self.udpDiscovery)
        }
        discovery?.restart()
        Task { await udp?.restart() }
        let found = lock.withLock { () -> DiscoveredDevice? in
            guard let peer = peers[deviceId] else { return nil }
            peer.retry?.cancel()
            peer.retry = nil
            // The tries that were spent are given back, so the burst can run
            // again after this try.
            peer.attempt = 0
            guard peer.device.host.isEmpty == false else { return nil }
            return DiscoveredDevice(
                id: peer.device.id,
                name: peer.device.name,
                type: peer.device.type,
                protocolVersion: peer.device.protocolVersion,
                host: peer.device.host,
                port: peer.device.port,
                hostName: peer.device.hostName
            )
        }
        guard let found else {
            DebugLog.write("[CKonnekt] \(deviceId) has no address to try")
            return false
        }
        connect(to: found)
        return true
    }

    // MARK: - Helpers

    /// How many bytes a file has.
    ///
    /// The size is read from the file itself, so the phone can be told how
    /// much is coming before the first byte goes out. The file is not read
    /// into memory to find this out.
    private func fileSize(of url: URL) throws -> Int {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else {
            throw LinkError.transport("The size of \(url.lastPathComponent) could not be read.")
        }
        return size
    }

    /// Starts tracking one payload operation for a phone.
    func beginPayloadOperation(
        for deviceId: String,
        transferId: String? = nil,
        expectedTrustEpoch: UUID? = nil
    ) -> (operationId: UUID, trustEpoch: UUID)? {
        lock.withLock {
            guard let peer = peers[deviceId], peer.device.isPaired else {
                return nil
            }
            if let expectedTrustEpoch, peer.trustEpoch != expectedTrustEpoch {
                return nil
            }
            let id = UUID()
            payloadOperations[deviceId, default: [:]][id] = PayloadOperationState(
                transferId: transferId,
                trustEpoch: peer.trustEpoch
            )
            return (id, peer.trustEpoch)
        }
    }

    /// Attaches the task that does one payload operation.
    func attachPayloadTask(
        _ task: Task<Void, Never>,
        operationId: UUID,
        for deviceId: String
    ) {
        let shouldCancel = lock.withLock { () -> Bool in
            guard var operation = payloadOperations[deviceId]?[operationId] else {
                return true
            }
            if operation.cancelled {
                return true
            }
            operation.task = task
            payloadOperations[deviceId]?[operationId] = operation
            return false
        }
        if shouldCancel { task.cancel() }
    }

    /// Stops tracking one payload operation.
    private func finishPayloadOperation(operationId: UUID, for deviceId: String) {
        lock.withLock {
            payloadOperations[deviceId]?.removeValue(forKey: operationId)
            if payloadOperations[deviceId]?.isEmpty == true {
                payloadOperations.removeValue(forKey: deviceId)
            }
        }
    }

    /// Cancels the payload operation behind one visible transfer.
    ///
    /// The transfer id is the exact local id used by the Files page. Other
    /// transfers for the same phone keep running.
    public func cancelTransfer(transferId: String, deviceId: String) {
        let tasks = lock.withLock { () -> [Task<Void, Never>] in
            guard var operations = payloadOperations[deviceId] else { return [] }
            var tasks: [Task<Void, Never>] = []
            for (operationId, var operation) in operations {
                guard operation.transferId == transferId else { continue }
                operation.cancelled = true
                operations[operationId] = operation
                if let task = operation.task {
                    tasks.append(task)
                }
            }
            payloadOperations[deviceId] = operations
            return tasks
        }
        for task in tasks { task.cancel() }
    }

    /// Cancels every payload operation for one phone.
    private func cancelPayloadOperations(for deviceId: String) {
        let tasks = lock.withLock { () -> [Task<Void, Never>] in
            let operations = payloadOperations.removeValue(forKey: deviceId) ?? [:]
            return operations.values.compactMap(\.task)
        }
        for task in tasks { task.cancel() }
    }

    /// The device id a link belongs to.
    private func owner(of link: PeerLink) -> String? {
        lock.withLock {
            peers.values.first { $0.link === link || $0.pendingLink === link }?.device.id
        }
    }

    /// Tells the app that the device list changed.
    private func publishDevices() {
        onEvent(.devicesChanged(devices))
    }
}

// MARK: - A description that keeps the contents out of the log

extension ConnectionManager.Event: CustomStringConvertible {
    /// A short description of the event, without what the packets carry.
    ///
    /// The default description of a packet prints its whole body, and the
    /// body holds the messages, the notifications, the clipboard text and the
    /// passwords that come with a phone. This one names the kind of event
    /// and the packet type, and nothing else.
    public var description: String {
        switch self {
        case .devicesChanged(let devices):
            "devicesChanged(\(devices.count))"
        case .pairRequested(let deviceId, let name, let replacesExistingTrust, _):
            "pairRequested(\(deviceId), \(name), replacesExistingTrust: \(replacesExistingTrust))"
        case .trustRevoked(let deviceId, _):
            "trustRevoked(\(deviceId))"
        case .pairingFinished(let deviceId, let result, _):
            "pairingFinished(\(deviceId), \(result))"
        case .packet(let deviceId, let packet, _, _):
            "packet(\(deviceId), \(packet.type))"
        case .notificationRefreshRequested(let deviceId, _, _):
            "notificationRefreshRequested(\(deviceId))"
        case .discoveryFailed(let error):
            "discoveryFailed(\(error))"
        case .failure(let error):
            "failure(\(error))"
        case .transferProgress(let deviceId, let transferId, let sent, let total, _):
            "transferProgress(\(deviceId), \(transferId), \(sent)/\(total))"
        case .transferFinished(let deviceId, let transferId, let ok, _, _):
            "transferFinished(\(deviceId), \(transferId), ok: \(ok))"
        case .clipboardImage(let deviceId, let filename, _, _):
            "clipboardImage(\(deviceId), \(filename))"
        case .smsAttachment(let deviceId, let identifier, _, _):
            "smsAttachment(\(deviceId), \(identifier))"
        case .notificationIcon(let deviceId, let notificationId, let hash, _, _):
            "notificationIcon(\(deviceId), \(notificationId), \(hash))"
        case .notificationIconUnavailable(let deviceId, let notificationId, let hash, _):
            "notificationIconUnavailable(\(deviceId), \(notificationId), \(hash))"
        }
    }
}
