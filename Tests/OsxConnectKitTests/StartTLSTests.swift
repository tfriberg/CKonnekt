import CryptoKit
import Foundation
import NIOCore
import NIOPosix
import Testing

@testable import OsxConnectKit

/// Builds an identity the way the app does, but without touching the keychain.
private func makeHostIdentity(deviceId: String) -> CertificateStore.HostIdentity {
    let key = P256.Signing.PrivateKey()
    let certificate = SelfSignedCertificate.make(commonName: deviceId, privateKey: key)
    return CertificateStore.HostIdentity(
        deviceId: deviceId,
        certificateData: certificate.certificateData,
        privateKeyData: KeyMaterial.sec1PrivateKeyDER(key),
        privateKey: key
    )
}

/// Collects what a link reports, so a test can look back at it.
private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [PeerLink.Event] = []
    private var settled = false
    private var link: PeerLink?

    /// Keeps the link, so a test can look at its state.
    func hold(_ link: PeerLink) {
        lock.lock()
        self.link = link
        lock.unlock()
    }

    /// The moment the TLS handshake finished, if it has.
    var handshakeCompletedAt: UInt64? {
        lock.lock()
        defer { lock.unlock() }
        return link?.handshakeCompletedAt
    }

    func record(_ event: PeerLink.Event) {
        lock.lock()
        events.append(event)
        switch event {
        case .state(.ready), .state(.failed), .state(.closed):
            settled = true
        default:
            break
        }
        lock.unlock()
    }

    /// True once the link has reached a final state.
    var reachedFinalState: Bool {
        lock.lock()
        defer { lock.unlock() }
        return settled
    }

    var all: [PeerLink.Event] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }

    var identities: [DeviceIdentity] {
        all.compactMap {
            if case .identity(let identity) = $0 { return identity }
            return nil
        }
    }

    var certificates: [PeerCertificate] {
        all.compactMap {
            if case .certificate(let certificate) = $0 { return certificate }
            return nil
        }
    }

    var failure: LinkError? {
        for event in all {
            if case .state(.failed(let error)) = event { return error }
        }
        return nil
    }
}

@Suite("StartTLS")
struct StartTLSTests {
    /// The two sides of a link, with the Mac opening the connection.
    private struct Pair {
        let mac: EventLog
        let phone: EventLog
        let macId: String
        let phoneId: String
        let macCertificate: Data
        let phoneCertificate: Data
        let group: MultiThreadedEventLoopGroup

        func shutDown() async {
            try? await group.shutdownGracefully()
        }
    }

    /// Waits for a link to settle, but not forever.
    ///
    /// The wait is a loop instead of a continuation, so a cancelled test
    /// ends instead of waiting for a promise that nobody will keep.
    private func waitForOutcome(_ log: EventLog) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(10))
        while clock.now < deadline {
            if log.reachedFinalState { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw LinkError.timedOut
    }

    /// Starts a phone on the loopback interface and connects to it as the Mac.
    ///
    /// The roles follow the protocol. The Mac opens the TCP connection and
    /// becomes the TLS server. The phone accepts and becomes the TLS client.
    private func connectPair(
        macPinsPhoneCertificate: Bool
    ) async throws -> Pair {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()

        let macIdentity = makeHostIdentity(deviceId: macId)
        let phoneIdentity = makeHostIdentity(deviceId: phoneId)
        let macTLS = try TLSContext(identity: macIdentity)
        let phoneTLS = try TLSContext(identity: phoneIdentity)

        let macLog = EventLog()
        let phoneLog = EventLog()

        // The Mac pinned the phone's certificate the first time they paired.
        // A test can break that on purpose.
        let pinned = macPinsPhoneCertificate ? phoneIdentity.certificateData : Data([0x00])

        let server = try await ServerBootstrap(group: group)
            .serverChannelOption(.backlog, value: 16)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                let link = PeerLink(
                    role: .responder,
                    identity: DeviceIdentity(id: phoneId, name: "Phone"),
                    tlsContext: phoneTLS,
                    expectedDeviceId: nil,
                    pinnedCertificate: { _ in nil },
                    onEvent: { phoneLog.record($0) }
                )
                phoneLog.hold(link)
                return channel.pipeline.addHandler(link)
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
        let port = server.localAddress?.port ?? 0

        _ = try await ClientBootstrap(group: group)
            .channelInitializer { channel in
                let link = PeerLink(
                    role: .initiator,
                    identity: DeviceIdentity(id: macId, name: "Mac"),
                    tlsContext: macTLS,
                    expectedDeviceId: phoneId,
                    pinnedCertificate: { _ in pinned },
                    onEvent: { macLog.record($0) }
                )
                macLog.hold(link)
                return channel.pipeline.addHandler(link)
            }
            .connect(host: "127.0.0.1", port: port)
            .get()

        return Pair(
            mac: macLog,
            phone: phoneLog,
            macId: macId,
            phoneId: phoneId,
            macCertificate: macIdentity.certificateData,
            phoneCertificate: phoneIdentity.certificateData,
            group: group
        )
    }

    @Test("A link upgrades to TLS in place")
    func upgradeInPlace() async throws {
        let pair = try await connectPair(macPinsPhoneCertificate: true)
        defer { Task { await pair.shutDown() } }

        // Both sides have to reach a final state, which only happens after
        // the TLS handshake and the second identity exchange.
        try await waitForOutcome(pair.mac)
        try await waitForOutcome(pair.phone)

        #expect(pair.mac.failure == nil)
        #expect(pair.phone.failure == nil)

        // Each side learned the other's name and id.
        #expect(pair.mac.identities.first?.id == pair.phoneId)
        #expect(pair.mac.identities.first?.name == "Phone")
        #expect(pair.phone.identities.first?.id == pair.macId)
        #expect(pair.phone.identities.first?.name == "Mac")

        // The identity that came through the encrypted channel carries the
        // capabilities, which the plaintext one does not.
        #expect(pair.mac.identities.first?.incomingCapabilities.isEmpty == false)
        #expect(pair.phone.identities.first?.outgoingCapabilities.isEmpty == false)

        // Each side saw the other's certificate, and it is the right one.
        #expect(pair.mac.certificates.first?.der == pair.phoneCertificate)
        #expect(pair.phone.certificates.first?.der == pair.macCertificate)
        #expect(pair.mac.certificates.first?.commonName == pair.phoneId)
        #expect(pair.phone.certificates.first?.commonName == pair.macId)

        // Both sides know when their handshake finished. That moment is what
        // tells the two sides apart when they opened a connection at the
        // same time, so both can keep the same one.
        #expect(pair.mac.handshakeCompletedAt != nil)
        #expect(pair.phone.handshakeCompletedAt != nil)
    }

    @Test("A certificate that is not the one we pinned is refused")
    func wrongCertificateIsRefused() async throws {
        let pair = try await connectPair(macPinsPhoneCertificate: false)
        defer { Task { await pair.shutDown() } }

        // The Mac pinned the wrong bytes, so its check must reject the
        // phone's certificate.
        try await waitForOutcome(pair.mac)
        try await waitForOutcome(pair.phone)

        #expect(pair.mac.failure == .certificateRejected)
    }
}
