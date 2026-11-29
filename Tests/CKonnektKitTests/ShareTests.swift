import Foundation
import NIOPosix
import Testing
@testable import CKonnektKit

/// A small thread-safe flag for the payload tests.
private final class PayloadTestFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set() {
        lock.lock()
        defer { lock.unlock() }
        stored = true
    }
}

/// Lets an asynchronous test wait for a callback from NIO's event loop.
private final class PayloadTestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Bool?
    private var waiter: CheckedContinuation<Bool, Never>?

    func wait() async -> Bool {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(returning: result)
                return
            }
            waiter = continuation
            lock.unlock()
        }
    }

    func succeed() {
        finish(true)
    }

    func fail() {
        finish(false)
    }

    private func finish(_ value: Bool) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = value
        let continuation = waiter
        waiter = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}

@Suite("Share packets")
struct SharePacketsTests {
    @Test("A file going to the phone carries its name, size and port")
    func filePacket() {
        let packet = ShareRequest.file(filename: "holiday-photo.jpg", size: 2_411_724, port: 1742)
        #expect(packet.type == NetworkPacket.PacketType.shareRequest.rawValue)
        #expect(packet.string("filename") == "holiday-photo.jpg")
        #expect(packet.payloadSize == 2_411_724)
        #expect(packet.payloadTransferInfo?["port"] == .number(1742))
    }

    @Test("A file coming from the phone is read")
    func parseIncoming() throws {
        let packet = NetworkPacket(
            type: .shareRequest,
            body: ["filename": .string("invoice.pdf")],
            payloadSize: 184_320,
            payloadTransferInfo: ["port": .number(1739)]
        )
        let request = try #require(ShareRequest.parse(packet))
        #expect(request.filename == "invoice.pdf")
        #expect(request.size == 184_320)
        #expect(request.port == 1739)
    }

    @Test("A packet that is not a share is ignored")
    func wrongType() {
        #expect(ShareRequest.parse(NetworkPacket(type: .ping)) == nil)
    }

    @Test("Progress is read under the names the phone uses")
    func progress() throws {
        let packet = NetworkPacket(type: .shareRequestUpdate, body: [
            "transferId": .string("transfer-1"),
            "progress": .number(4096),
            "payloadSize": .number(8192),
        ])
        let progress = try #require(ShareProgress.parse(packet))
        #expect(progress.transferId == "transfer-1")
        #expect(progress.bytes == 4096)
        #expect(progress.total == 8192)
    }

    @Test("A folder in the name cannot escape the download folder")
    func safeName() {
        #expect(TransferFilename.safe("../../etc/passwd") == "passwd")
        #expect(TransferFilename.safe("invoice.pdf") == "invoice.pdf")
        #expect(TransferFilename.safe("..") == "Untitled")
        #expect(TransferFilename.safe("") == "Untitled")
    }

    @Test("A name that is taken gets a number, the way Finder does it")
    func uniqueName() {
        let taken: Set<String> = ["photo.jpg", "photo 2.jpg"]
        let name = TransferFilename.unique("photo.jpg", in: URL(fileURLWithPath: "/tmp"), exists: { taken.contains($0) })
        #expect(name == "photo 3.jpg")
        #expect(TransferFilename.unique("other.jpg", in: URL(fileURLWithPath: "/tmp"), exists: { taken.contains($0) }) == "other.jpg")
    }
}

@Suite("Payload socket")
struct PayloadTransferTests {
    /// The bytes travel over a second TLS socket, on a port of their own.
    /// This sends a file to itself and reads it back, over the loopback
    /// interface, so the whole path is exercised.
    @Test("A file goes over the payload socket and comes back whole")
    func roundTrip() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)

        // Big enough to go out in more than one piece.
        let bytes = Data((0..<300_000).map { UInt8($0 % 251) })
        let destination = folder.appending(path: "received.bin")

        let send = try await PayloadTransfer.startSending(
            data: bytes,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            onProgress: { _ in }
        )
        #expect(PayloadTransfer.portRange.contains(send.port))

        try await PayloadTransfer.receive(
            from: "127.0.0.1",
            port: send.port,
            size: bytes.count,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            to: destination,
            onProgress: { _ in }
        )
        try await send.finished.get()

        let received = try Data(contentsOf: destination)
        #expect(received == bytes)

        try await group.shutdownGracefully()
    }

    /// A file is read from the disk as it goes out, in pieces, so a large
    /// file never has to fit in memory all at once.
    @Test("A file on disk goes over the payload socket and comes back whole")
    func roundTripFromDisk() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-disk-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)

        // Big enough to go out in more than one piece.
        let bytes = Data((0..<300_000).map { UInt8($0 % 251) })
        let source = folder.appending(path: "source.bin")
        try bytes.write(to: source)
        let destination = folder.appending(path: "received.bin")

        let send = try await PayloadTransfer.startSending(
            source: .file(url: source, size: bytes.count),
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            onProgress: { _ in }
        )
        #expect(PayloadTransfer.portRange.contains(send.port))

        try await PayloadTransfer.receive(
            from: "127.0.0.1",
            port: send.port,
            size: bytes.count,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            to: destination,
            onProgress: { _ in }
        )
        try await send.finished.get()

        let received = try Data(contentsOf: destination)
        #expect(received == bytes)

        try await group.shutdownGracefully()
    }

    /// The phone waits ten seconds for the payload connection, so an address
    /// the network turns down is tried again and the next address is tried
    /// as well. The bytes still arrive.
    @Test("A payload arrives even when the first address is wrong")
    func wrongAddressFirst() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-addresses-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)

        let bytes = Data(repeating: 0x5A, count: 4096)
        let destination = folder.appending(path: "received.bin")

        let send = try await PayloadTransfer.startSending(
            data: bytes,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            onProgress: { _ in }
        )

        try await PayloadTransfer.receive(
            from: ["ckonnekt-no-such-device.invalid", "127.0.0.1"],
            port: send.port,
            size: bytes.count,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            to: destination,
            onProgress: { _ in }
        )
        try await send.finished.get()

        let received = try Data(contentsOf: destination)
        #expect(received == bytes)

        try await group.shutdownGracefully()
    }

    /// A file that is shorter than the size the phone was told must fail,
    /// not hang. The phone would wait for bytes that never come.
    @Test("A file shorter than the announced size fails the transfer")
    func shortFileFails() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-short-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)

        let bytes = Data(repeating: 0x3C, count: 1024)
        let source = folder.appending(path: "short.bin")
        try bytes.write(to: source)
        let destination = folder.appending(path: "short-received.bin")

        // The phone is told the file is twice as big as it is.
        let send = try await PayloadTransfer.startSending(
            source: .file(url: source, size: bytes.count * 2),
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            onProgress: { _ in }
        )

        let receiveTask = Task {
            try await PayloadTransfer.receive(
                from: "127.0.0.1",
                port: send.port,
                size: bytes.count * 2,
                deviceId: identity.deviceId,
                tls: tls,
                pinnedCertificate: identity.certificateData,
                group: group,
                to: destination,
                onProgress: { _ in }
            )
        }

        var sendFailed = false
        do {
            try await send.finished.get()
        } catch {
            sendFailed = true
        }
        #expect(sendFailed)

        var receiveFailed = false
        do {
            try await receiveTask.value
        } catch {
            receiveFailed = true
        }
        #expect(receiveFailed)
        #expect(FileManager.default.fileExists(atPath: destination.path) == false)

        try? await group.shutdownGracefully()
    }

    /// Cancelling an outgoing payload closes the accepted child channel.
    ///
    /// The test pauses the writer after its first chunk, so the phone's
    /// connection is known to be active before the cancel arrives.
    @Test("Cancelling an outgoing payload closes the active channel")
    func cancelOutgoingPayload() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-cancel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)

        let bytes = Data(repeating: 0xA5, count: PayloadTransfer.chunkSize * 3)
        let started = PayloadTestGate()
        let resume = DispatchSemaphore(value: 0)
        let blocked = PayloadTestFlag()
        let send = try await PayloadTransfer.startSending(
            data: bytes,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            onProgress: { _ in
                if blocked.value == false {
                    blocked.set()
                    started.succeed()
                    resume.wait()
                }
            }
        )
        let destination = folder.appending(path: "cancelled.bin")
        let receiveTask = Task {
            try await PayloadTransfer.receive(
                from: "127.0.0.1",
                port: send.port,
                size: bytes.count,
                deviceId: identity.deviceId,
                tls: tls,
                pinnedCertificate: identity.certificateData,
                group: group,
                to: destination,
                onProgress: { _ in }
            )
        }

        let timeout = Task { () -> Void in
            try? await Task.sleep(for: .seconds(5))
            started.fail()
        }
        let didStart = await started.wait()
        timeout.cancel()
        if didStart == false { resume.signal() }
        #expect(didStart)

        send.cancel()
        resume.signal()

        var sendFailed = false
        do {
            try await send.finished.get()
        } catch {
            sendFailed = true
        }
        #expect(sendFailed)

        var receiveFailed = false
        do {
            try await receiveTask.value
        } catch {
            receiveFailed = true
        }
        #expect(receiveFailed)
        #expect(FileManager.default.fileExists(atPath: destination.path) == false)
        try? await group.shutdownGracefully()
    }

    /// Cancelling an incoming payload removes its part file and never leaves
    /// a finished file behind.
    @Test("Cancelling an incoming payload does not finish the file")
    func cancelIncomingPayload() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-cancel-in-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)

        let bytes = Data(repeating: 0x5A, count: PayloadTransfer.chunkSize * 3)
        let send = try await PayloadTransfer.startSending(
            data: bytes,
            deviceId: identity.deviceId,
            tls: tls,
            pinnedCertificate: identity.certificateData,
            group: group,
            onProgress: { _ in }
        )
        let destination = folder.appending(path: "cancelled-in.bin")
        let started = PayloadTestGate()
        let resume = DispatchSemaphore(value: 0)
        let blocked = PayloadTestFlag()
        let receiveTask = Task {
            try await PayloadTransfer.receive(
                from: "127.0.0.1",
                port: send.port,
                size: bytes.count,
                deviceId: identity.deviceId,
                tls: tls,
                pinnedCertificate: identity.certificateData,
                group: group,
                to: destination,
                onProgress: { _ in
                    if blocked.value == false {
                        blocked.set()
                        started.succeed()
                        resume.wait()
                    }
                }
            )
        }

        let timeout = Task { () -> Void in
            try? await Task.sleep(for: .seconds(5))
            started.fail()
        }
        let didStart = await started.wait()
        timeout.cancel()
        if didStart == false { resume.signal() }
        #expect(didStart)

        receiveTask.cancel()
        resume.signal()

        var receiveFailed = false
        do {
            try await receiveTask.value
        } catch {
            receiveFailed = true
        }
        #expect(receiveFailed)
        #expect(FileManager.default.fileExists(atPath: destination.path) == false)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .filter { $0.hasSuffix(".part") } ?? []
        #expect(leftovers.isEmpty)

        send.cancel()
        _ = try? await send.finished.get()
        try? await group.shutdownGracefully()
    }

    /// Cancelling an incoming payload while the socket is still connecting
    /// stops it at once.
    ///
    /// The TCP connection has not answered yet, so there is no channel to
    /// close. The task must still end, and its part file must not stay on
    /// disk while the connection attempt is still hanging.
    @Test("Cancelling an incoming payload while connecting stops it at once")
    func cancelIncomingPayloadWhileConnecting() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-cancel-connect-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let destination = folder.appending(path: "cancelled-connect.bin")

        let receiveTask = Task {
            try await PayloadTransfer.receive(
                // An address that does not answer. The connect stays pending
                // until it is cancelled.
                from: "10.0.2.1",
                port: 9,
                size: 16,
                deviceId: identity.deviceId,
                tls: tls,
                pinnedCertificate: identity.certificateData,
                group: group,
                to: destination,
                onProgress: { _ in }
            )
        }

        // Let the connect start before the cancel arrives.
        try await Task.sleep(for: .milliseconds(200))
        let clock = ContinuousClock()
        let started = clock.now
        receiveTask.cancel()

        var receiveFailed = false
        do {
            try await receiveTask.value
        } catch {
            receiveFailed = true
        }
        let elapsed = clock.now - started

        #expect(receiveFailed)
        #expect(elapsed < .seconds(2))
        #expect(FileManager.default.fileExists(atPath: destination.path) == false)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .filter { $0.hasSuffix(".part") } ?? []
        #expect(leftovers.isEmpty)
        try? await group.shutdownGracefully()
    }

    /// A payload socket that cannot connect ends cleanly.
    ///
    /// The connection failure happens before the collector sees the channel,
    /// so the receive promise has to be completed on that path too.
    @Test("A payload receive that cannot connect fails cleanly")
    func receiveConnectionFailure() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appending(path: "CKonnekt-payload-refused-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = CertificateStore(directory: folder)
        let identity = try store.hostIdentity()
        let tls = try TLSContext(identity: identity)
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let destination = folder.appending(path: "refused.bin")

        var failed = false
        do {
            try await PayloadTransfer.receive(
                from: "127.0.0.1",
                port: 1,
                size: 1,
                deviceId: identity.deviceId,
                tls: tls,
                pinnedCertificate: identity.certificateData,
                group: group,
                to: destination,
                onProgress: { _ in }
            )
        } catch {
            failed = true
        }
        #expect(failed)
        #expect(FileManager.default.fileExists(atPath: destination.path) == false)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?
            .filter { $0.hasSuffix(".part") } ?? []
        #expect(leftovers.isEmpty)
        try? await group.shutdownGracefully()
    }
}
