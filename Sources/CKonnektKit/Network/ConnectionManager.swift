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
        /// The packet types the phone says it accepts.
        ///
        /// The phone sends these in its identity packet. A phone that takes
        /// images on the clipboard says so here, and one that does not, does
        /// not.
        public var incomingCapabilities: Set<String> = []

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
            isCharging: Bool? = nil,
            incomingCapabilities: Set<String> = []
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
            self.incomingCapabilities = incomingCapabilities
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
        case packet(deviceId: String, packet: NetworkPacket, receivedAt: Date)
        /// The Mac asked the phone for the alerts it is showing right now.
        case notificationRefreshRequested(deviceId: String, requestedAt: Date)
        /// The search for phones on the network failed.
        case discoveryFailed(LinkError)
        /// Something went wrong.
        case failure(LinkError)
        /// A file is on its way.
        case transferProgress(deviceId: String, transferId: String, sent: Int, total: Int)
        /// A file arrived, or did not.
        case transferFinished(deviceId: String, transferId: String, ok: Bool, message: String)
        /// An image came from the phone's clipboard.
        case clipboardImage(deviceId: String, filename: String, data: Data)
        /// A full file attached to a message came from the phone.
        case smsAttachment(deviceId: String, uniqueIdentifier: String, data: Data)
        /// The app icon for a phone notification came from the phone.
        case notificationIcon(deviceId: String, notificationId: String, hash: String, data: Data)
        /// The app icon for a phone notification did not arrive.
        case notificationIconUnavailable(deviceId: String, notificationId: String, hash: String)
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
        var pairing = Pairing()
        /// A pairing request that is waiting for the link to come up.
        var pendingPairPacket: NetworkPacket?
        /// True when the phone has been asked for the alerts it is showing.
        var didAskForNotifications = false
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
    /// Whether the Mac can currently turn remote key presses into macOS key
    /// events. The app supplies this because Accessibility permission belongs
    /// to the app, not to the network layer.
    private let remoteKeyboardAvailable: @Sendable () -> Bool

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
        self.deviceName = deviceName ?? Host.current().localizedName ?? "Mac"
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

    /// True when the phone says it takes packets of that type.
    ///
    /// The phone lists the types it accepts in its identity packet. A phone
    /// that has not sent one yet is asked, so the answer is not known until
    /// the link is up.
    public func accepts(_ packetType: String, from deviceId: String) -> Bool {
        lock.withLock { peers[deviceId]?.device.incomingCapabilities.contains(packetType) ?? false }
    }

    /// Remembers where a phone was last seen.
    ///
    /// The address of a phone changes when it takes another network, so the
    /// name is kept and resolved again when the link is made. A paired phone
    /// is reached at once, without waiting for the search to find it.
    public func remember(host: String, port: UInt16, name: String, for deviceId: String) {
        guard host.isEmpty == false else { return }

        let shouldConnect = lock.withLock { () -> Bool in
            let peer = peers[deviceId] ?? Peer(device: Device(
                id: deviceId,
                name: name,
                type: "phone",
                host: host,
                port: port,
                status: .discovered,
                isPaired: certificateStore.pinnedCertificate(for: deviceId) != nil,
                lastSeen: Date()
            ))
            peer.device.host = host
            peer.device.port = port
            if peer.device.name.isEmpty { peer.device.name = name }
            peers[deviceId] = peer
            return peer.device.isPaired && peer.link == nil && peer.pendingLink == nil
        }

        publishDevices()
        guard shouldConnect else { return }
        connect(to: DiscoveredDevice(
            id: deviceId,
            name: name,
            type: "phone",
            protocolVersion: NetworkPacket.protocolVersion,
            host: host,
            port: port
        ))
    }

    // MARK: - Pairing

    /// Asks the phone to pair with this Mac.
    ///
    /// The phone shows a prompt. The answer comes back as a pairing packet.
    public func pair(with deviceId: String) {
        let peer = lock.withLock { peers[deviceId] }
        guard let peer else {
            onEvent(.pairingFinished(deviceId: deviceId, result: .failed(
                "The phone is not connected."
            )))
            return
        }

        let packet = lock.withLock { peer.pairing.startRequesting() }

        // The phone may still be connecting. The request goes out as soon as
        // the link is ready to carry it.
        if peer.link?.state == .ready {
            peer.link?.send(packet)
        } else {
            lock.withLock { peer.pendingPairPacket = packet }
        }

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
    ///
    /// The packet is dropped when the link is not ready. A link that is still
    /// handshaking would put the bytes on the wire in the clear.
    ///
    /// The outcome says whether the packet went out, so the app can tell the
    /// user when a text never left the Mac.
    @discardableResult
    public func send(_ packet: NetworkPacket, to deviceId: String) -> SendOutcome {
        guard let peer = lock.withLock({ peers[deviceId] }) else {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the phone \(deviceId) is not known")
            return .noPhone
        }
        guard let link = peer.link, link.state == .ready else {
            DebugLog.write("[CKonnekt] dropped \(packet.type): the link to \(deviceId) is not ready")
            return .linkNotReady
        }
        guard link.send(packet) else { return .linkNotReady }
        return .sent
    }

    /// Makes the phone ring, so it can be found in the room.
    public func ring(deviceId: String) {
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
        guard let link = peer.link, link.state == .ready else { return .linkNotReady }

        // The time is taken before the request goes out. An answer can arrive
        // before the app handles this event, so the time lets the app tell
        // which rows belong to the new snapshot.
        let requestedAt = Date()
        guard link.send(NotificationRequests.currentAlerts()) else { return .linkNotReady }

        lock.withLock { peer.didAskForNotifications = true }
        onEvent(.notificationRefreshRequested(deviceId: deviceId, requestedAt: requestedAt))
        return .sent
    }

    // MARK: - Files

    /// Sends a file to a phone.
    ///
    /// The bytes travel over a second TLS socket on a port of their own. The
    /// packet tells the phone which port to come to.
    public func sendFile(at url: URL, transferId: String, to deviceId: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                let data = try Data(contentsOf: url)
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
                        total: data.count
                    ))
                }
                self.send(
                    ShareRequest.file(filename: url.lastPathComponent, size: data.count, port: payload.port),
                    to: deviceId
                )
                try await payload.finished.get()
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: true,
                    message: ""
                ))
            } catch {
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: false,
                    message: error.localizedDescription
                ))
            }
        }
    }

    /// Sends an image from the Mac clipboard to a phone.
    ///
    /// The bytes travel over a second TLS socket, the same way a shared
    /// file does. The packet names the file and the port to come to.
    public func sendClipboardFile(data: Data, filename: String, to deviceId: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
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
                ) { _ in }
                self.send(
                    ClipboardPackets.file(filename: filename, size: data.count, port: payload.port),
                    to: deviceId
                )
                try await payload.finished.get()
                DebugLog.write("[CKonnekt] the clipboard image is away")
            } catch {
                DebugLog.write("[CKonnekt] the clipboard image did not get there: \(error)")
            }
        }
    }

    /// Takes the app icon that came with a phone notification.
    ///
    /// The PNG travels over the payload socket named by the notification
    /// packet. The phone keeps the socket open for a short time, waiting for
    /// this connection.
    public func receiveNotificationIcon(packet: NetworkPacket, from deviceId: String) {
        let notificationId = packet.string("id") ?? ""
        let hash = packet.string("payloadHash") ?? ""
        Task { [weak self] in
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
                let host = self.lock.withLock { self.peers[deviceId]?.device.host } ?? ""
                guard host.isEmpty == false else {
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
                    from: host,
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
                    data: data
                ))
            } catch {
                DebugLog.write("[CKonnekt] the notification icon did not arrive: \(error)")
                self.onEvent(.notificationIconUnavailable(
                    deviceId: deviceId,
                    notificationId: notificationId,
                    hash: hash
                ))
            }
        }
    }

    /// Takes an image the phone sent for the clipboard.
    ///
    /// The bytes travel over a second TLS socket, the same way a shared
    /// file does. The image lands on the Mac clipboard when it is whole.
    public func receiveClipboardFile(packet: NetworkPacket, from deviceId: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let port = packet.payloadTransferInfo?["port"]?.numberValue.map({ UInt16($0) }),
                      let size = packet.payloadSize
                else {
                    throw LinkError.transport("The phone did not say where the image is.")
                }
                let host = self.lock.withLock { self.peers[deviceId]?.device.host } ?? ""
                guard host.isEmpty == false else {
                    throw LinkError.transport("The phone's address is not known.")
                }
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let folder = FileManager.default.temporaryDirectory
                    .appending(path: "CKonnekt", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appending(path: TransferFilename.safe(packet.string("filename") ?? "clipboard.png"))
                try await PayloadTransfer.receive(
                    from: host,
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
                    filename: file.lastPathComponent,
                    data: data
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
    public func receiveSmsAttachment(packet: NetworkPacket, from deviceId: String) {
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let port = packet.payloadTransferInfo?["port"]?.numberValue.map({ UInt16($0) }),
                      let size = packet.payloadSize
                else {
                    throw LinkError.transport("The phone did not say where the attachment is.")
                }
                let identifier = packet.string("filename") ?? ""
                let host = self.lock.withLock { self.peers[deviceId]?.device.host } ?? ""
                guard host.isEmpty == false else {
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
                    from: host,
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
                    data: data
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
        to folder: URL
    ) {
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let port = request.port, let size = request.size else {
                    throw LinkError.transport("The phone did not say where the file is.")
                }
                let host = self.lock.withLock { self.peers[deviceId]?.device.host } ?? ""
                guard host.isEmpty == false else {
                    throw LinkError.transport("The phone's address is not known.")
                }
                guard let tls = self.lock.withLock({ self.tlsContext }) else {
                    throw LinkError.transport("The link is not ready.")
                }
                let pinned = self.certificateStore.pinnedCertificate(for: deviceId)
                let name = TransferFilename.unique(TransferFilename.safe(request.filename), in: folder)
                let file = folder.appending(path: name)
                try await PayloadTransfer.receive(
                    from: host,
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
                        total: size
                    ))
                }
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: true,
                    message: file.path
                ))
            } catch {
                self.onEvent(.transferFinished(
                    deviceId: deviceId,
                    transferId: transferId,
                    ok: false,
                    message: error.localizedDescription
                ))
            }
        }
    }

    // MARK: - Events from the network

    private func handle(providerEvent event: LinkProvider.Event) {
        switch event {
        case .listening:
            break
        case .link(let link, let deviceId):
            // The phone opened the connection to us. We learn its id from
            // the identity packet it sends. When we opened the connection,
            // the id is already known, but the link is not the one we talk
            // over until the phone has said who it is. It waits as the
            // pending link, because the phone may open a connection to us at
            // the same time.
            guard let deviceId else { return }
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
    private func deviceFound(_ found: DiscoveredDevice) {
        let needsConnect = lock.withLock { () -> Bool in
            if let peer = peers[found.id] {
                // We already know it. The address may have changed.
                let oldHost = peer.device.host
                let oldPort = peer.device.port
                // A sighting without an address does not throw away the one
                // we know. The phone's mDNS record is stale now and then,
                // and the address we have is still good.
                if found.host.isEmpty == false {
                    peer.device.host = found.host
                    peer.device.port = found.port
                }
                peer.device.name = found.name.isEmpty ? peer.device.name : found.name
                peer.device.type = found.type == "unknown" ? peer.device.type : found.type
                peer.device.protocolVersion = found.protocolVersion
                // A phone whose address changed needs a new link, unless
                // there is one in use or one on its way.
                let addressChanged = oldHost != peer.device.host || oldPort != peer.device.port
                return addressChanged
                    && peer.link == nil
                    && peer.pendingLink == nil
                    && peer.device.host.isEmpty == false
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
            // A phone without an address is still worth listing. The
            // address arrives later, or the phone opens a connection to this
            // Mac, which carries the address with it.
            return !found.host.isEmpty
        }

        publishDevices()
        if needsConnect { connect(to: found) }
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
                // The link is not the one we talk to until the phone has
                // told us who it is. Until then it waits, because the phone
                // may open a connection to us at the same time.
                self.lock.withLock {
                    self.peers[found.id]?.pendingLink = link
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
        // The phone may have opened a connection to us while we were opening
        // one to it. The phone keeps the connection whose identity arrived
        // last, and our identity goes out right after our handshake is done.
        // The connection whose handshake finished last is therefore the one
        // the phone keeps, and it is the one this side keeps too. Both sides
        // end up on the same connection, and the other one is closed.
        var stale: PeerLink?
        var kept: PeerLink?
        var linkChanged = false
        lock.withLock {
            if let peer = peers[identity.id] {
                if peer.pendingLink === link {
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
                peer.device.isPaired = certificateStore.pinnedCertificate(for: identity.id) != nil
                peer.device.incomingCapabilities = identity.incomingCapabilities
            } else {
                // A phone we did not find yet, for example one that connected
                // to us on its own.
                let device = Device(
                    id: identity.id,
                    name: identity.name,
                    type: identity.type.rawValue,
                    host: link.remoteHost ?? "",
                    status: .connected,
                    isPaired: certificateStore.pinnedCertificate(for: identity.id) != nil,
                    lastSeen: Date(),
                    incomingCapabilities: identity.incomingCapabilities
                )
                let peer = Peer(device: device)
                peer.link = link
                kept = link
                peers[identity.id] = peer
            }
            peers[identity.id]?.attempt = 0
        }
        publishDevices()

        // The connection that was not kept is closed now that the one that
        // is kept is in place. The phone does the same on its side.
        DebugLog.write(
            "[CKonnekt] identity for \(identity.id): kept \(Self.describe(kept)) closing \(Self.describe(stale))"
        )
        stale?.close()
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
            guard let id = owner(of: link) else { return }
            // A link that never became the one we talk to does not change
            // anything. The phone may have opened a connection to us while
            // we were opening one to it, and the spare one failing must not
            // take the working one down.
            let isEstablished = lock.withLock { () -> Bool in
                guard let peer = peers[id] else { return false }
                if peer.pendingLink === link {
                    peer.pendingLink = nil
                }
                guard peer.link === link else { return false }
                peer.device.status = .offline
                peer.device.lastSeen = peer.device.lastSeen ?? Date()
                peer.didAskForNotifications = false
                return true
            }
            guard isEstablished else { return }
            publishDevices()
            if error != .closed { onEvent(.failure(error)) }
            scheduleRetry(for: id)
        case .closed:
            guard let id = owner(of: link) else { return }
            let isEstablished = lock.withLock { () -> Bool in
                guard let peer = peers[id] else { return false }
                if peer.pendingLink === link {
                    peer.pendingLink = nil
                }
                guard peer.link === link else { return false }
                peer.device.status = .offline
                peer.link = nil
                peer.didAskForNotifications = false
                return true
            }
            guard isEstablished else { return }
            publishDevices()
            scheduleRetry(for: id)
        case .connecting, .handshaking:
            break
        }
    }

    /// A packet arrived from a phone.
    private func packetArrived(_ packet: NetworkPacket, on link: PeerLink) {
        guard let id = owner(of: link) else { return }
        let receivedAt = Date()
        DebugLog.write("[CKonnekt] packet from \(id): \(packet.type) \(packet.body)")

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

        onEvent(.packet(deviceId: id, packet: packet, receivedAt: receivedAt))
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
            guard let peer = peers[deviceId], peer.didAskForNotifications == false else {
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
            peers.values.first { $0.link === link || $0.pendingLink === link }?.device.id
        }
    }

    /// Tells the app that the device list changed.
    private func publishDevices() {
        onEvent(.devicesChanged(devices))
    }
}
