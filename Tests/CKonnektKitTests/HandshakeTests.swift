import CryptoKit
import Foundation
import NIOCore
import NIOPosix
import Testing

@testable import CKonnektKit

/// Builds an identity the way the app does, but without touching the keychain.
private func makeQuietHostIdentity(deviceId: String) -> CertificateStore.HostIdentity {
    let key = P256.Signing.PrivateKey()
    let certificate = SelfSignedCertificate.make(commonName: deviceId, privateKey: key)
    return CertificateStore.HostIdentity(
        deviceId: deviceId,
        certificateData: certificate.certificateData,
        privateKeyData: KeyMaterial.sec1PrivateKeyDER(key),
        privateKey: key
    )
}

/// Collects the states a link goes through.
private final class StateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [PeerLink.State] = []
    private var waiters: [CheckedContinuation<Bool, Never>] = []

    func record(_ state: PeerLink.State) {
        lock.lock()
        states.append(state)
        let waiter = waiters.isEmpty ? nil : waiters.removeFirst()
        lock.unlock()
        waiter?.resume(returning: true)
    }

    var all: [PeerLink.State] {
        lock.lock()
        defer { lock.unlock() }
        return states
    }

    /// Waits until the link reports a failure.
    func waitForFailure(timeout: Duration) async throws -> Bool {
        try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    self.lock.lock()
                    if self.states.contains(where: { state in
                        if case .failed = state { return true }
                        return false
                    }) {
                        self.lock.unlock()
                        continuation.resume(returning: true)
                    } else {
                        self.waiters.append(continuation)
                        self.lock.unlock()
                    }
                }
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                return false
            }
            let result = try await group.next()
            group.cancelAll()
            return result ?? false
        }
    }
}

@Suite("The handshake")
struct HandshakeTests {
    /// A phone that takes the socket and then says nothing must not keep the
    /// connection open for good.
    ///
    /// The link is given up on, so the Mac can call the phone again.
    @Test("A phone that does not answer is given up on")
    func givesUpOnASilentPhone() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let identity = DeviceIdentity(id: macId, name: "Mac")
        let macTLS = try TLSContext(identity: makeQuietHostIdentity(deviceId: macId))

        // The phone takes the connection and says nothing at all.
        let quietPhone = try await ServerBootstrap(group: group)
            .serverChannelOption(.backlog, value: 1)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.addHandlers([PingPongHandler()])
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
        let phonePort = quietPhone.localAddress?.port ?? 0

        let states = StateBox()
        let link = PeerLink(
            role: .initiator,
            identity: identity,
            tlsContext: macTLS,
            expectedDeviceId: nil,
            pinnedCertificate: { _ in nil },
            handshakeTimeout: .milliseconds(300),
            onEvent: { event in
                if case .state(let state) = event { states.record(state) }
            }
        )

        let channel = try await ClientBootstrap(group: group)
            .channelInitializer { channel in
                channel.pipeline.addHandler(link)
            }
            .connect(host: "127.0.0.1", port: Int(phonePort))
            .get()

        let failed = try await states.waitForFailure(timeout: .seconds(5))
        #expect(failed == true)

        try? await channel.close()
        try? await quietPhone.close()
    }
}

/// A handler that answers nothing.
private final class PingPongHandler: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        // The phone says nothing back.
        context.fireChannelRead(data)
    }
}
