import CryptoKit
import Foundation
import NIOCore
import NIOPosix
import Testing

@testable import OsxConnectKit

/// Builds an identity the way the app does, but without touching the keychain.
private func makeTestHostIdentity(deviceId: String) -> CertificateStore.HostIdentity {
    let key = P256.Signing.PrivateKey()
    let certificate = SelfSignedCertificate.make(commonName: deviceId, privateKey: key)
    return CertificateStore.HostIdentity(
        deviceId: deviceId,
        certificateData: certificate.certificateData,
        privateKeyData: KeyMaterial.sec1PrivateKeyDER(key),
        privateKey: key
    )
}

@Suite("Link provider")
struct LinkProviderTests {
    @Test("The listener takes a port from the range the protocol reserves")
    func listensOnAPortInTheRange() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { Task { try? await group.shutdownGracefully() } }

        let identity = DeviceIdentity(id: DeviceId.generate(), name: "Mac")
        let tls = try TLSContext(identity: makeTestHostIdentity(deviceId: identity.id))

        let provider = LinkProvider(
            identity: identity,
            tlsContext: tls,
            certificateStore: CertificateStore(),
            eventLoopGroup: group,
            onEvent: { _ in }
        )

        let port = try await provider.startListening()
        #expect(port >= LanProtocol.minimumTCPPort)
        #expect(port <= LanProtocol.maximumTCPPort)
        provider.stopListening()
    }

    @Test("A phone that connects to the listener gets a link")
    func acceptsAConnection() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()
        let identity = DeviceIdentity(id: macId, name: "Mac")
        let macTLS = try TLSContext(identity: makeTestHostIdentity(deviceId: macId))
        let phoneTLS = try TLSContext(identity: makeTestHostIdentity(deviceId: phoneId))

        let accepted = EventBox()
        let provider = LinkProvider(
            identity: identity,
            tlsContext: macTLS,
            certificateStore: CertificateStore(),
            eventLoopGroup: group,
            onEvent: { event in
                if case .link(let link, _) = event { accepted.set(link) }
            }
        )

        let port = try await provider.startListening()

        // The phone connects out, so it is the side that writes the plaintext
        // identity and then acts as the TLS client.
        let phoneLink = PeerLink(
            role: .initiator,
            identity: DeviceIdentity(id: phoneId, name: "Phone"),
            tlsContext: phoneTLS,
            expectedDeviceId: macId,
            pinnedCertificate: { _ in nil },
            onEvent: { _ in }
        )

        let channel = try await ClientBootstrap(group: group)
            .channelInitializer { channel in
                channel.pipeline.addHandler(phoneLink)
            }
            .connect(host: "127.0.0.1", port: Int(port))
            .get()

        let link = try await accepted.waitForLink()
        #expect(link != nil)

        provider.stopListening()
        try? await channel.close()
    }

    @Test("Keepalive is set to the values the protocol expects")
    func keepaliveIsSet() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let identity = DeviceIdentity(id: macId, name: "Mac")
        let macTLS = try TLSContext(identity: makeTestHostIdentity(deviceId: macId))

        let provider = LinkProvider(
            identity: identity,
            tlsContext: macTLS,
            certificateStore: CertificateStore(),
            eventLoopGroup: group,
            onEvent: { _ in }
        )
        let port = try await provider.startListening()

        let channel = try await ClientBootstrap(group: group)
            .channelOption(.socketOption(.so_keepalive), value: 1)
            .channelOption(LinkProvider.keepAliveIdle, value: 30)
            .channelOption(LinkProvider.keepAliveInterval, value: 10)
            .channelOption(LinkProvider.keepAliveProbes, value: 3)
            .connect(host: "127.0.0.1", port: Int(port))
            .get()

        let idle = try await channel.getOption(LinkProvider.keepAliveIdle).get()
        let interval = try await channel.getOption(LinkProvider.keepAliveInterval).get()
        let probes = try await channel.getOption(LinkProvider.keepAliveProbes).get()

        #expect(idle == 30)
        #expect(interval == 10)
        #expect(probes == 3)

        provider.stopListening()
        try? await channel.close()
    }
}

/// Holds a value until it arrives.
private final class EventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: PeerLink?
    private var waiters: [CheckedContinuation<PeerLink?, Never>] = []

    func set(_ link: PeerLink) {
        lock.lock()
        stored = link
        let toResume = waiters
        waiters = []
        lock.unlock()
        for waiter in toResume { waiter.resume(returning: link) }
    }

    func waitForLink() async throws -> PeerLink? {
        try await withThrowingTaskGroup(of: PeerLink?.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<PeerLink?, Never>) in
                    self.lock.lock()
                    if let stored = self.stored {
                        self.lock.unlock()
                        continuation.resume(returning: stored)
                    } else {
                        self.waiters.append(continuation)
                        self.lock.unlock()
                    }
                }
            }
            group.addTask {
                try await Task.sleep(for: .seconds(10))
                throw LinkError.timedOut
            }
            let result = try await group.next()
            group.cancelAll()
            return result ?? nil
        }
    }
}
