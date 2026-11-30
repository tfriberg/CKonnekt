import Foundation
import NIOCore
import NIOSSL
import NIOTLS

/// One connection to a phone.
///
/// The KDE Connect protocol upgrades a TCP socket to TLS in place, so this
/// handler covers both phases. The plaintext identity goes first, then the
/// TLS handler enters the pipeline, then the second identity exchange
/// happens inside the encrypted channel.
///
/// The roles flip between the two sides. The side that opens the connection
/// becomes the TLS server, and the side that accepts becomes the TLS client.
/// [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt)
public final class PeerLink: ChannelDuplexHandler, @unchecked Sendable {
    public typealias InboundIn = ByteBuffer
    public typealias OutboundIn = ByteBuffer
    public typealias OutboundOut = ByteBuffer

    /// Which side opened the TCP connection.
    public enum Role: Sendable {
        /// We opened it. We write the plaintext identity and then act as the
        /// TLS server.
        case initiator
        /// The phone opened it. We read its plaintext identity and then act
        /// as the TLS client.
        case responder
    }

    /// How long the phone has to finish the handshake.
    ///
    /// The stock desktop client gives the phone one second to send its
    /// encrypted identity, and the stock Android client waits ten seconds on
    /// the socket. A phone that takes the socket and then says nothing must
    /// not hold the connection open for good: the link is closed, so the
    /// Mac can call the phone again.
    public static let handshakeTimeout: TimeAmount = .seconds(10)

    /// Which part of the handshake the link is in.
    ///
    /// The plaintext identity comes first, and only the side that accepted
    /// the connection reads it. Everything after that is encrypted.
    private enum Phase: Sendable {
        case plaintext
        case encrypted
    }

    /// Where the link is in its life.
    public enum State: Sendable, Equatable {
        /// The socket is open but the handshake has not started.
        case connecting
        /// The handshake is running.
        case handshaking
        /// Both identities have been exchanged. The link carries traffic.
        case ready
        /// The link failed.
        case failed(LinkError)
        /// The link closed.
        case closed
    }

    /// Something the link reports.
    public enum Event: Sendable {
        /// The link changed state.
        case state(State)
        /// The phone's identity, taken from the encrypted channel.
        case identity(DeviceIdentity)
        /// The phone's certificate, taken from the encrypted channel.
        case certificate(PeerCertificate)
        /// A packet arrived.
        case packet(NetworkPacket)
    }

    let role: Role
    let identity: DeviceIdentity
    let tlsContext: TLSContext
    let pinnedCertificate: @Sendable (String) -> Data?
    let onEvent: @Sendable (Event) -> Void

    /// Where the link is now.
    public private(set) var state: State = .connecting {
        didSet {
            guard state != oldValue else { return }
            // The link is done with the handshake once it is ready, and a
            // link that failed or closed is done with it too.
            if state != .connecting && state != .handshaking {
                handshakeTimeoutTask?.cancel()
                handshakeTimeoutTask = nil
            }
            onEvent(.state(state))
        }
    }

    /// The phone's device id, once we know it.
    public private(set) var deviceId: String?
    /// The phone's identity, once the encrypted exchange finishes.
    public private(set) var peerIdentity: DeviceIdentity?
    /// The phone's certificate, once the handshake finishes.
    public private(set) var peerCertificate: PeerCertificate?

    /// The address of the phone at the other end of the socket.
    ///
    /// It is nil until the socket is up. It is the phone's own address, not
    /// the one it listens on, so it only helps when the phone connected to
    /// us.
    public var remoteHost: String? {
        channel?.remoteAddress?.ipAddress
    }

    /// The moment the TLS handshake finished, in nanoseconds.
    ///
    /// It is nil until the handshake is done. Two links to the same phone are
    /// told apart by this, because the phone keeps the connection whose
    /// identity arrived last, and the identity goes out right after the
    /// handshake.
    public private(set) var handshakeCompletedAt: UInt64?

    private var channel: Channel?
    private var tlsHandler: NIOSSLHandler?
    private var expectedDeviceId: String?
    private var pending = ByteBuffer()
    private var reader = PacketReader()
    private var sawSecureIdentity = false
    /// The task that gives up on a phone that does not finish the handshake.
    private var handshakeTimeoutTask: Scheduled<Void>?
    /// How long the phone has to finish the handshake.
    private var handshakeTimeout: TimeAmount
    /// Which part of the handshake the link is in.
    ///
    /// The side that opened the connection writes its identity and goes
    /// straight to TLS. The side that accepted reads the identity first.
    private var phase: Phase

    init(
        role: Role,
        identity: DeviceIdentity,
        tlsContext: TLSContext,
        expectedDeviceId: String?,
        pinnedCertificate: @escaping @Sendable (String) -> Data?,
        handshakeTimeout: TimeAmount = PeerLink.handshakeTimeout,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.role = role
        self.identity = identity
        self.tlsContext = tlsContext
        self.expectedDeviceId = expectedDeviceId
        self.pinnedCertificate = pinnedCertificate
        self.handshakeTimeout = handshakeTimeout
        self.onEvent = onEvent
        self.deviceId = expectedDeviceId
        self.phase = role == .initiator ? .encrypted : .plaintext
    }

    // MARK: - Lifecycle

    public func handlerAdded(context: ChannelHandlerContext) {
        channel = context.channel
    }

    public func channelActive(context: ChannelHandlerContext) {
        context.fireChannelActive()

        // The phone has a moment to finish the handshake. The wait starts
        // here, so a phone that takes the socket and then says nothing is
        // given up on too.
        scheduleHandshakeTimeout(channel: context.channel)

        guard role == .initiator else { return }

        // The side that opened the connection writes its identity first, then
        // starts the handshake. The phone reads that line and then starts its
        // side of the handshake.
        //
        // The write goes out before the TLS handler is in the pipeline, so
        // these bytes leave the socket in the clear. They are already in the
        // channel's own write buffer by the time the handler goes in, and
        // adding a handler never replays what is already queued.
        let packet = identity.connectionPacket(
            targetDeviceId: expectedDeviceId ?? "",
            targetProtocolVersion: NetworkPacket.protocolVersion
        )
        context.writeAndFlush(wrapOutboundOut(ByteBuffer(bytes: packet.serialized)), promise: nil)
        startTLS(context: context, leftover: nil)
    }

    public func channelInactive(context: ChannelHandlerContext) {
        state = .closed
        context.fireChannelInactive()
    }

    public func errorCaught(context: ChannelHandlerContext, error: Error) {
        fail(.transport(error.localizedDescription))
        context.close(promise: nil)
    }

    // MARK: - Reading

    public func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer = unwrapInboundIn(data)

        switch phase {
        case .plaintext:
            // The plaintext identity comes first, and the handshake starts
            // once its line is complete.
            pending.writeBuffer(&buffer)
            readPlainIdentity(context: context)
        case .encrypted:
            // The handshake is running, so these bytes are the encrypted
            // channel.
            readSecure(context: context, buffer: &buffer)
        }
    }

    /// Looks for the plaintext identity line.
    private func readPlainIdentity(context: ChannelHandlerContext) {
        let view = pending.readableBytesView
        guard let newline = view.firstIndex(of: 0x0A) else { return }

        let length = newline - view.startIndex
        guard let line = pending.readBytes(length: length) else { return }
        pending.moveReaderIndex(forwardBy: 1)

        guard let packet = NetworkPacket.parse(Data(line)),
              let peer = DeviceIdentity(packet: packet)
        else {
            fail(.unreadableIdentity)
            context.close(promise: nil)
            return
        }

        // The phone told us who it is. Everything from here on is checked
        // against that name.
        expectedDeviceId = peer.id
        deviceId = peer.id

        // Any bytes after the line are the start of the handshake. They have
        // to go back into the pipeline so the TLS handler sees them.
        let leftover = pending
        pending.clear()

        startTLS(context: context, leftover: leftover)
    }

    /// Reads packets from the encrypted channel.
    private func readSecure(context: ChannelHandlerContext, buffer: inout ByteBuffer) {
        let bytes = buffer.readBytes(length: buffer.readableBytes) ?? []
        for packet in reader.append(Data(bytes)) {
            handle(packet: packet, context: context)
        }
    }

    private func handle(packet: NetworkPacket, context: ChannelHandlerContext) {
        guard packet.type == NetworkPacket.PacketType.identity.rawValue else {
            onEvent(.packet(packet))
            return
        }

        guard !sawSecureIdentity else {
            onEvent(.packet(packet))
            return
        }
        sawSecureIdentity = true

        guard let peer = DeviceIdentity(packet: packet) else {
            fail(.unreadableIdentity)
            context.close(promise: nil)
            return
        }

        // The phone must not change its name or its protocol version half way
        // through the handshake.
        if let expectedDeviceId, peer.id != expectedDeviceId {
            fail(.deviceIdChanged)
            context.close(promise: nil)
            return
        }
        guard peer.protocolVersion == identity.protocolVersion else {
            fail(.protocolVersionChanged)
            context.close(promise: nil)
            return
        }

        peerIdentity = peer
        deviceId = peer.id
        onEvent(.identity(peer))
        state = .ready
    }

    // MARK: - The TLS upgrade

    /// Puts the TLS handler at the front of the pipeline.
    ///
    /// The socket is never replaced. The handler decrypts what comes in and
    /// encrypts what goes out, so the connection underneath stays the same
    /// one the phone accepted.
    ///
    /// - Parameter leftover: Bytes that arrived before the handler was in
    ///   place. They belong to the handshake and must be replayed into it.
    private func startTLS(context: ChannelHandlerContext, leftover: ByteBuffer?) {
        guard let deviceId = expectedDeviceId else {
            fail(.unreadableIdentity)
            context.close(promise: nil)
            return
        }

        state = .handshaking

        do {
            let handler: NIOSSLHandler
            switch role {
            case .initiator:
                handler = tlsContext.serverHandler(
                    deviceId: deviceId,
                    pinnedCertificate: pinnedCertificate(deviceId)
                ) { [weak self] error in
                    self?.fail(error)
                }
            case .responder:
                handler = try tlsContext.clientHandler(
                    deviceId: deviceId,
                    pinnedCertificate: pinnedCertificate(deviceId)
                ) { [weak self] error in
                    self?.fail(error)
                }
            }
            tlsHandler = handler

            // We are on the event loop, so the handler is in the pipeline as
            // soon as this returns. Putting it first means it sees the raw
            // bytes, and everything after it sees the decrypted ones.
            try context.pipeline.syncOperations.addHandler(handler, name: "tls", position: .first)

            // From here on the channel carries encrypted bytes.
            phase = .encrypted

            // The bytes that arrived before the handler was in place have to
            // go through it, or the handshake would start in the middle.
            if let leftover, leftover.readableBytes > 0 {
                context.pipeline.fireChannelRead(leftover)
            }
        } catch {
            fail(.transport(error.localizedDescription))
            context.close(promise: nil)
        }
    }

    /// Gives the phone a moment to finish the handshake.
    ///
    /// A phone that takes the socket and then says nothing must not keep the
    /// connection open for good. The link is closed when the phone does not
    /// answer in time, so the Mac can call the phone again.
    private func scheduleHandshakeTimeout(channel: Channel) {
        handshakeTimeoutTask?.cancel()
        handshakeTimeoutTask = channel.eventLoop.scheduleTask(in: handshakeTimeout) { [weak self] in
            guard let self, self.state == .connecting || self.state == .handshaking else { return }
            self.fail(.transport("The phone did not finish the handshake."))
            channel.close(promise: nil)
        }
    }

    public func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let event = event as? TLSUserEvent, case .handshakeCompleted = event {
            // The handshake is done. Send our identity inside the encrypted
            // channel, the same way the phone does.
            //
            // The moment the handshake finishes is the moment the phone
            // receives our identity. When both sides opened a connection at
            // the same time, the phone keeps the connection whose identity
            // arrived last. Recording the moment lets this side make the
            // same choice, so both sides end up on the same connection.
            handshakeCompletedAt = DispatchTime.now().uptimeNanoseconds
            DebugLog.write(
                "[CKonnekt] handshake done for \(deviceId ?? "?") as \(role == .initiator ? "server" : "client")"
            )

            let packet = identity.secureIdentityPacket()
            context.writeAndFlush(wrapOutboundOut(ByteBuffer(bytes: packet.serialized)), promise: nil)

            if let tlsHandler, let certificate = tlsHandler.peerCertificate,
               let peer = KeyMaterial.peerCertificate(certificate)
            {
                peerCertificate = peer
                onEvent(.certificate(peer))
            }
        }
        context.fireUserInboundEventTriggered(event)
    }

    // MARK: - Sending

    /// Sends a packet over the encrypted channel.
    ///
    /// False when there is no channel to send it on, so the caller knows the
    /// packet was dropped.
    @discardableResult
    public func send(_ packet: NetworkPacket) -> Bool {
        guard let channel else {
            DebugLog.write("[CKonnekt] dropped \(packet.type): there is no channel")
            return false
        }
        // The type is logged, never the body. The body holds the messages,
        // the notifications, the clipboard text and the passwords that come
        // with a phone.
        DebugLog.write("[CKonnekt] sending \(packet.type)")
        channel.writeAndFlush(ByteBuffer(bytes: packet.serialized), promise: nil)
        return true
    }

    /// Closes the link.
    public func close() {
        channel?.close(promise: nil)
    }

    private func fail(_ reason: LinkError) {
        state = .failed(reason)
    }
}
