import Foundation
import NIOPosix
import Testing
@testable import OsxConnectKit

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
            .appending(path: "OsxConnect-payload-\(UUID().uuidString)")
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
}
