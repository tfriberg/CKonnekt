import Foundation
import NIOCore
import NIOPosix

/// The second TLS socket that a file's bytes travel on.
///
/// The protocol sends the bytes over a socket of their own, on a port in the
/// range the protocol reserves. The packet only carries the port: the
/// receiver takes the address from the link it already has, so the bytes
/// always come back the way they went.
public enum PayloadTransfer {
    /// The ports the protocol reserves for payload sockets.
    public static let portRange: ClosedRange<UInt16> = 1739...1764

    /// How many bytes go out in one piece.
    static let chunkSize = 256 * 1024

    /// A payload socket that is waiting for the phone.
    public struct Send: Sendable {
        /// The port the phone connects to.
        public let port: UInt16
        /// The future that finishes when the bytes are away.
        public let finished: EventLoopFuture<Void>
    }

    /// Listens for the phone and sends the file to it.
    ///
    /// The call returns as soon as the port is open. The file goes out when
    /// the phone connects, and the future says how it went.
    public static func startSending(
        data: Data,
        deviceId: String,
        tls: TLSContext,
        pinnedCertificate: Data?,
        group: EventLoopGroup,
        onProgress: @escaping @Sendable (Int) -> Void
    ) async throws -> Send {
        var lastError: Error?
        for port in portRange {
            let promise = group.next().makePromise(of: Void.self)
            let bootstrap = ServerBootstrap(group: group)
                .serverChannelOption(ChannelOptions.backlog, value: 4)
                .childChannelInitializer { channel in
                    // The handlers are put in the pipeline here, on the
                    // event loop, so nothing has to carry them across.
                    let ssl = tls.serverHandler(deviceId: deviceId, pinnedCertificate: pinnedCertificate)
                    let writer = PayloadWriter(data: data, onProgress: onProgress, promise: promise)
                    do {
                        try channel.pipeline.syncOperations.addHandler(ssl, name: "tls", position: .first)
                        try channel.pipeline.syncOperations.addHandler(writer)
                        return channel.eventLoop.makeSucceededVoidFuture()
                    } catch {
                        return channel.eventLoop.makeFailedFuture(error)
                    }
                }

            let server: Channel
            do {
                server = try await bootstrap.bind(host: "::", port: Int(port)).get()
            } catch {
                // The port is taken, or the network says no. Try the next.
                lastError = error
                continue
            }

            // The listener has done its job once the file is away.
            promise.futureResult.whenComplete { _ in server.close(promise: nil) }
            return Send(port: port, finished: promise.futureResult)
        }
        throw lastError ?? LinkError.transport("No free port for the file.")
    }

    /// Fetches a file from the phone.
    ///
    /// The bytes go to a temporary file that is renamed when the last one
    /// arrives, so a half-finished file never looks finished.
    public static func receive(
        from host: String,
        port: UInt16,
        size: Int,
        deviceId: String,
        tls: TLSContext,
        pinnedCertificate: Data?,
        group: EventLoopGroup,
        to file: URL,
        onProgress: @escaping @Sendable (Int) -> Void
    ) async throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appending(path: "." + file.lastPathComponent + ".part")
        try? FileManager.default.removeItem(at: temporary)
        FileManager.default.createFile(atPath: temporary.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: temporary) else {
            throw LinkError.transport("The file could not be opened for writing.")
        }

        let promise = group.next().makePromise(of: Void.self)
        let collector = PayloadCollector(
            size: size,
            handle: handle,
            onProgress: onProgress,
            promise: promise
        )
        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                do {
                    let ssl = try tls.clientHandler(deviceId: deviceId, pinnedCertificate: pinnedCertificate)
                    try channel.pipeline.syncOperations.addHandler(ssl, name: "tls", position: .first)
                    try channel.pipeline.syncOperations.addHandler(collector)
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }

        do {
            _ = try await bootstrap.connect(host: host, port: Int(port)).get()
            try await promise.futureResult.get()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }

        // The last byte is in. The file takes the name it should have.
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }
}

/// Sends the bytes of one file.
private final class PayloadWriter: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private let data: Data
    private let onProgress: @Sendable (Int) -> Void
    private let promise: EventLoopPromise<Void>
    private var offset = 0

    init(data: Data, onProgress: @escaping @Sendable (Int) -> Void, promise: EventLoopPromise<Void>) {
        self.data = data
        self.onProgress = onProgress
        self.promise = promise
    }

    func channelActive(context: ChannelHandlerContext) {
        writeNext(context.channel)
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        promise.fail(error)
        context.close(promise: nil)
    }

    /// Writes the next piece, and the one after that, until the file is out.
    private func writeNext(_ channel: Channel) {
        guard offset < data.count else {
            channel.writeAndFlush(ByteBuffer()).whenComplete { _ in
                self.promise.succeed(())
                channel.close(promise: nil)
            }
            return
        }
        let end = min(offset + PayloadTransfer.chunkSize, data.count)
        var buffer = channel.allocator.buffer(capacity: end - offset)
        buffer.writeBytes(data[offset..<end])
        offset = end
        let sent = offset
        channel.writeAndFlush(buffer).whenComplete { result in
            switch result {
            case .success:
                self.onProgress(sent)
                self.writeNext(channel)
            case .failure(let error):
                self.promise.fail(error)
                channel.close(promise: nil)
            }
        }
    }
}

/// Takes the bytes of one file in.
private final class PayloadCollector: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer

    private let size: Int
    private let handle: FileHandle
    private let onProgress: @Sendable (Int) -> Void
    private let promise: EventLoopPromise<Void>
    private var received = 0

    init(size: Int, handle: FileHandle, onProgress: @escaping @Sendable (Int) -> Void, promise: EventLoopPromise<Void>) {
        self.size = size
        self.handle = handle
        self.onProgress = onProgress
        self.promise = promise
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var buffer = unwrapInboundIn(data)
        let count = buffer.readableBytes
        guard count > 0 else { return }
        if let bytes = buffer.readBytes(length: count) {
            try? handle.write(contentsOf: Data(bytes))
        }
        received += count
        onProgress(received)
        guard received >= size else { return }
        try? handle.close()
        promise.succeed(())
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        guard received < size else { return }
        promise.fail(LinkError.transport("The file ended early."))
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        promise.fail(error)
        context.close(promise: nil)
    }
}
