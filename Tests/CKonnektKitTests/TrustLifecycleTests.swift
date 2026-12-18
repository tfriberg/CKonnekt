import Foundation
import Testing

@testable import CKonnektKit

/// Keeps events from the manager without making the test async.
private final class ConnectionEventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [ConnectionManager.Event] = []

    func append(_ event: ConnectionManager.Event) {
        lock.lock()
        defer { lock.unlock() }
        values.append(event)
    }

    var events: [ConnectionManager.Event] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

@Suite("Trust lifecycle")
struct TrustLifecycleTests {
    private func makeStore() throws -> (CertificateStore, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "CKonnekt-trust-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (CertificateStore(directory: folder), folder)
    }

    private func makeManager(
        store: CertificateStore,
        events: ConnectionEventBox
    ) -> ConnectionManager {
        ConnectionManager(certificateStore: store) { event in
            events.append(event)
        }
    }

    private func foundPhone(_ id: String) -> DiscoveredDevice {
        DiscoveredDevice(
            id: id,
            name: "Test Phone",
            type: "phone",
            protocolVersion: NetworkPacket.protocolVersion,
            host: "",
            port: 0
        )
    }

    /// A pinned certificate is the trust that survives a Mac restart.
    ///
    /// The phone can take that trust back with `pair: false` even when the
    /// in-memory pairing negotiation starts empty. The manager must remove
    /// only that phone's certificate and reject its old epoch.
    @Test("A restored trusted phone can unpair the Mac")
    func restoredPhoneCanUnpair() async throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let phoneID = "PHONE_RESTORED_TRUST_0000000000000001"
        try store.pin(Data([1, 2, 3]), for: phoneID)

        let events = ConnectionEventBox()
        let manager = makeManager(store: store, events: events)
        manager.deviceFound(foundPhone(phoneID))
        let oldEpoch = try #require(manager.trustEpoch(for: phoneID))
        #expect(manager.device(id: phoneID)?.isPaired == true)
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: oldEpoch))

        let operation = try #require(manager.beginPayloadOperation(
            for: phoneID,
            transferId: "remote-unpair-transfer"
        ))
        let payloadTask = Task { () -> Void in try? await Task.sleep(for: .seconds(60)) }
        manager.attachPayloadTask(
            payloadTask,
            operationId: operation.operationId,
            for: phoneID
        )

        manager.handle(pairPacket: Pairing.reject(), from: phoneID)
        await payloadTask.value
        #expect(payloadTask.isCancelled)

        #expect(store.pinnedCertificate(for: phoneID) == nil)
        #expect(manager.device(id: phoneID)?.isPaired == false)
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: oldEpoch) == false)
        #expect(events.events.contains { event in
            if case .trustRevoked(let deviceID, _) = event {
                return deviceID == phoneID
            }
            return false
        })

        // The phone may ask to pair again before the app handles the
        // revocation. The request still says that it ends the old work.
        manager.handle(pairPacket: Pairing.request(now: Date()), from: phoneID)
        #expect(events.events.contains { event in
            if case .pairRequested(let deviceID, _, let endsPreviousTrust, _) = event {
                return deviceID == phoneID && endsPreviousTrust
            }
            return false
        })
    }

    /// A trusted phone that asks to pair again ends the old trust first.
    ///
    /// The current link stays open for the replacement request, but the old
    /// certificate and the old epoch cannot carry data into the new trust.
    @Test("A trusted phone asks to pair again")
    func trustedPhoneStartsReplacement() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let phoneID = "PHONE_REPLACES_TRUST_0000000000000001"
        try store.pin(Data([4, 5, 6]), for: phoneID)

        let events = ConnectionEventBox()
        let manager = makeManager(store: store, events: events)
        manager.deviceFound(foundPhone(phoneID))
        let oldEpoch = try #require(manager.trustEpoch(for: phoneID))

        manager.handle(pairPacket: Pairing.request(now: Date()), from: phoneID)

        #expect(store.pinnedCertificate(for: phoneID) == nil)
        #expect(manager.device(id: phoneID)?.isPaired == false)
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: oldEpoch) == false)
        #expect(events.events.contains { event in
            if case .pairRequested(let deviceID, _, let replaces, _) = event {
                return deviceID == phoneID && replaces
            }
            return false
        })
        #expect(events.events.contains { event in
            if case .trustRevoked(let deviceID, _) = event {
                return deviceID == phoneID
            }
            return false
        } == false)
    }

    /// A link admitted before trust was revoked cannot become live again.
    @Test("A stale link is refused after trust is revoked")
    func staleLinkIsRefused() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let phoneID = "PHONE_STALE_LINK_000000000000000001"
        try store.pin(Data([7, 8, 9]), for: phoneID)

        let events = ConnectionEventBox()
        let manager = makeManager(store: store, events: events)
        manager.deviceFound(foundPhone(phoneID))

        let host = try store.hostIdentity()
        let tls = try TLSContext(identity: host)
        let phoneIdentity = DeviceIdentity(id: phoneID, name: "Test Phone", type: .phone)
        let link = PeerLink(
            role: .initiator,
            identity: DeviceIdentity(id: host.deviceId, name: "Test Mac", type: .desktop),
            tlsContext: tls,
            expectedDeviceId: phoneID,
            pinnedCertificate: { _ in nil },
            onEvent: { _ in }
        )
        manager.handle(providerEvent: .link(link, deviceId: phoneID))
        manager.identityArrived(phoneIdentity, on: link)
        #expect(manager.device(id: phoneID)?.status == .connected)

        manager.unpair(with: phoneID)
        manager.identityArrived(phoneIdentity, on: link)

        #expect(manager.device(id: phoneID)?.status == .offline)
        #expect(manager.send(NetworkPacket(type: .ping), to: phoneID) == .notPaired)
    }

    /// Cancelling one visible transfer cancels only its payload operation.
    @Test("Cancelling a transfer leaves the phone's other transfers alone")
    func cancellingOneTransferIsExact() async throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let phoneID = "PHONE_EXACT_CANCEL_00000000000000001"
        try store.pin(Data([10, 11, 12]), for: phoneID)

        let events = ConnectionEventBox()
        let manager = makeManager(store: store, events: events)
        manager.deviceFound(foundPhone(phoneID))

        let first = try #require(manager.beginPayloadOperation(
            for: phoneID,
            transferId: "transfer-one"
        ))
        let second = try #require(manager.beginPayloadOperation(
            for: phoneID,
            transferId: "transfer-two"
        ))
        let firstTask = Task { () -> Void in try? await Task.sleep(for: .seconds(60)) }
        let secondTask = Task { () -> Void in try? await Task.sleep(for: .seconds(60)) }
        manager.attachPayloadTask(firstTask, operationId: first.operationId, for: phoneID)
        manager.attachPayloadTask(secondTask, operationId: second.operationId, for: phoneID)

        manager.cancelTransfer(transferId: "transfer-one", deviceId: phoneID)
        await firstTask.value
        #expect(firstTask.isCancelled)
        #expect(secondTask.isCancelled == false)

        manager.cancelTransfer(transferId: "transfer-two", deviceId: phoneID)
        await secondTask.value
        #expect(secondTask.isCancelled)
    }

    /// A phone that is paired again works under its new trust epoch.
    ///
    /// The old epoch stays rejected. The new one carries events and payload
    /// work again, so the phone is not left permanently untrusted.
    @Test("A phone that is paired again works under its new epoch")
    func rePairedPhoneWorksAgain() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let phoneID = "PHONE_RE_PAIRED_0000000000000000001"
        let certificate = Data([21, 22, 23])
        try store.pin(certificate, for: phoneID)

        let events = ConnectionEventBox()
        let manager = makeManager(store: store, events: events)
        manager.deviceFound(foundPhone(phoneID))
        let oldEpoch = try #require(manager.trustEpoch(for: phoneID))

        // The trusted phone asks to pair again. The old trust ends at once.
        manager.handle(pairPacket: Pairing.request(now: Date()), from: phoneID)
        let newEpoch = try #require(manager.trustEpoch(for: phoneID))
        #expect(newEpoch != oldEpoch)
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: oldEpoch) == false)
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: newEpoch) == false)

        // The user approves the new request. The phone is trusted again.
        try manager.establishTrust(certificate: certificate, for: phoneID)

        #expect(store.pinnedCertificate(for: phoneID) == certificate)
        #expect(manager.device(id: phoneID)?.isPaired == true)
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: newEpoch))
        #expect(manager.acceptsEvent(from: phoneID, trustEpoch: oldEpoch) == false)

        // Payload work belongs to the epoch it started in.
        #expect(manager.beginPayloadOperation(
            for: phoneID,
            transferId: "old-epoch",
            expectedTrustEpoch: oldEpoch
        ) == nil)
        #expect(manager.beginPayloadOperation(
            for: phoneID,
            transferId: "new-epoch",
            expectedTrustEpoch: newEpoch
        ) != nil)
    }

    /// A device-list snapshot from an older trust relationship is refused.
    ///
    /// Device-list events can be delivered out of order. An old snapshot must
    /// not put a removed phone back into the paired list.
    @Test("An old device snapshot is refused")
    func oldDeviceSnapshotIsRefused() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let phoneID = "PHONE_OLD_SNAPSHOT_00000000000000001"
        try store.pin(Data([31, 32, 33]), for: phoneID)

        let events = ConnectionEventBox()
        let manager = makeManager(store: store, events: events)
        manager.deviceFound(foundPhone(phoneID))
        let oldEpoch = try #require(manager.trustEpoch(for: phoneID))

        let oldSnapshot = ConnectionManager.Device(
            id: phoneID,
            name: "Test Phone",
            type: "phone",
            status: .connected,
            isPaired: true,
            trustEpoch: oldEpoch
        )
        #expect(manager.acceptsDeviceSnapshot(oldSnapshot))

        manager.unpair(with: phoneID)
        let newEpoch = try #require(manager.trustEpoch(for: phoneID))
        #expect(newEpoch != oldEpoch)

        // The snapshot from before the removal is stale now.
        #expect(manager.acceptsDeviceSnapshot(oldSnapshot) == false)
        let newSnapshot = ConnectionManager.Device(
            id: phoneID,
            name: "Test Phone",
            type: "phone",
            status: .offline,
            isPaired: false,
            trustEpoch: newEpoch
        )
        #expect(manager.acceptsDeviceSnapshot(newSnapshot))
    }
}
