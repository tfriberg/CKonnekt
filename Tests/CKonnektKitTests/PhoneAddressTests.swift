import CryptoKit
import Foundation
import NIOCore
import NIOPosix
import Testing

@testable import CKonnektKit

/// Builds an identity the way the app does, but without touching the keychain.
private func makeAddressTestIdentity(deviceId: String) -> CertificateStore.HostIdentity {
    let key = P256.Signing.PrivateKey()
    let certificate = SelfSignedCertificate.make(commonName: deviceId, privateKey: key)
    return CertificateStore.HostIdentity(
        deviceId: deviceId,
        certificateData: certificate.certificateData,
        privateKeyData: KeyMaterial.sec1PrivateKeyDER(key),
        privateKey: key
    )
}

@Suite("The address of a phone")
struct PhoneAddressTests {
    private func makeManager() -> ConnectionManager {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-address-\(UUID().uuidString)", directoryHint: .isDirectory)
        return ConnectionManager(certificateStore: CertificateStore(directory: folder)) { _ in }
    }

    private func sighting(
        host: String,
        hostName: String = "",
        port: UInt16 = 1716
    ) -> DiscoveredDevice {
        DiscoveredDevice(
            id: "ckonnektaddressphone00000000001",
            name: "Test Phone",
            type: "phone",
            protocolVersion: NetworkPacket.protocolVersion,
            host: host,
            port: port,
            hostName: hostName
        )
    }

    /// The address a phone was heard at is where the phone is.
    @Test("A phone that is heard at an address keeps that address")
    func keepsTheAddressItWasHeardAt() {
        let manager = makeManager()
        manager.deviceFound(sighting(host: "192.0.2.231"))
        let device = manager.device(id: "ckonnektaddressphone00000000001")
        #expect(device?.host == "192.0.2.231")
        #expect(device?.hostName.isEmpty == true)
    }

    /// The name the phone announces is kept next to the address.
    ///
    /// The address goes stale when the phone's WiFi flaps, and the name does
    /// not. The name is the way back to a phone that has moved, so it must
    /// not be thrown away when an address is already known.
    @Test("A phone that is heard at a name keeps the name next to the address")
    func keepsTheNameNextToTheAddress() {
        let manager = makeManager()
        manager.deviceFound(sighting(host: "192.0.2.231"))
        manager.deviceFound(sighting(
            host: "Android_64KPM57W.local",
            hostName: "Android_64KPM57W.local"
        ))
        let device = manager.device(id: "ckonnektaddressphone00000000001")
        // The address is still the place the Mac dials first.
        #expect(device?.host == "192.0.2.231")
        // The name is remembered, so it can be tried when the address is
        // stale.
        #expect(device?.hostName == "Android_64KPM57W.local")
    }

    /// A phone that is only heard by name is called by that name.
    @Test("A phone that is only heard by name is known by that name")
    func aPhoneHeardByNameOnly() {
        let manager = makeManager()
        manager.deviceFound(sighting(
            host: "Android_64KPM57W.local",
            hostName: "Android_64KPM57W.local"
        ))
        let device = manager.device(id: "ckonnektaddressphone00000000001")
        #expect(device?.host == "Android_64KPM57W.local")
        #expect(device?.hostName == "Android_64KPM57W.local")
    }

    /// The places a phone may be at are the address first and the name
    /// second.
    @Test("The places a phone may be at are the address first and the name second")
    func thePlacesAPhoneMayBeAt() {
        let found = sighting(
            host: "192.0.2.231",
            hostName: "Android_64KPM57W.local"
        )
        #expect(found.hosts == ["192.0.2.231", "Android_64KPM57W.local"])

        let onlyName = sighting(
            host: "Android_64KPM57W.local",
            hostName: "Android_64KPM57W.local"
        )
        #expect(onlyName.hosts == ["Android_64KPM57W.local"])
    }

    /// The second place a phone may be at is tried when the first one fails.
    ///
    /// This is the way back to a phone whose address has changed: the
    /// address the Mac knows is tried first, and the name is tried after it.
    @Test("The second place a phone may be at is tried when the first one fails")
    func triesTheSecondPlace() async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        defer { Task { try? await group.shutdownGracefully() } }

        let macId = DeviceId.generate()
        let phoneId = DeviceId.generate()
        let macIdentity = makeAddressTestIdentity(deviceId: macId)
        let phoneIdentity = makeAddressTestIdentity(deviceId: phoneId)
        let macTLS = try TLSContext(identity: macIdentity)
        let phoneTLS = try TLSContext(identity: phoneIdentity)

        // The Mac pinned the phone's certificate when they paired, so the
        // handshake can finish. The store is a folder, so the test does not
        // touch the keychain.
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-address-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CertificateStore(directory: folder)
        try store.pin(phoneIdentity.certificateData, for: phoneId)

        // The phone listens on the loopback interface and waits for the Mac
        // to call it.
        let phone = try await ServerBootstrap(group: group)
            .serverChannelOption(.backlog, value: 16)
            .serverChannelOption(.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                let link = PeerLink(
                    role: .responder,
                    identity: DeviceIdentity(id: phoneId, name: "Phone"),
                    tlsContext: phoneTLS,
                    expectedDeviceId: nil,
                    pinnedCertificate: { _ in nil },
                    onEvent: { _ in }
                )
                return channel.pipeline.addHandler(link)
            }
            .bind(host: "127.0.0.1", port: 0)
            .get()
        let port = phone.localAddress?.port ?? 0

        let provider = LinkProvider(
            identity: DeviceIdentity(id: macId, name: "Mac"),
            tlsContext: macTLS,
            certificateStore: store,
            eventLoopGroup: group,
            onEvent: { _ in }
        )

        // The first place is an address where nothing listens, so it is
        // refused at once. The second place is where the phone is.
        let link = try await provider.connect(
            hosts: ["::1", "127.0.0.1"],
            port: UInt16(port),
            deviceId: phoneId
        )
        #expect(link != nil)

        provider.stopListening()
        try? await phone.close()
    }
}
