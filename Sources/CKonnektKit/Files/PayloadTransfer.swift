import Foundation
import NIOConcurrencyHelpers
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
        /// Stops the listener when the transfer cannot continue.
        public let cancel: @Sendable () -> Void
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
            let state = PayloadSendState(promise: promise)
            let bootstrap = ServerBootstrap(group: group)
                .serverChannelOption(ChannelOptions.backlog, value: 4)
                .childChannelInitializer { channel in
                    // The handlers are put in the pipeline here, on the
                    // event loop, so nothing has to carry them across.
                    let ssl = tls.serverHandler(deviceId: deviceId, pinnedCertificate: pinnedCertificate)
                    state.attach(channel)
                    let writer = PayloadWriter(data: data, onProgress: onProgress, state: state)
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
                // The port is taken, or the network says no. The promise
                // belongs only to this unused attempt, so finish it before
                // trying the next port. Leaving it unfinished trips NIO's
                // promise-leak check.
                promise.succeed(())
                lastError = error
                continue
            }

            // The listener has done its job once the file is away.
            promise.futureResult.whenComplete { _ in server.close(promise: nil) }
            let cancel: @Sendable () -> Void = {
                state.cancel()
                server.close(promise: nil)
            }
            return Send(port: port, finished: promise.futureResult, cancel: cancel)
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
        // Every receive gets its own part file. Two phones can send the same
        // filename at the same time, and one receive must never remove or
        // overwrite the other receive's bytes.
        let temporary = folder.appending(
            path: ".\(UUID().uuidString)-\(file.lastPathComponent).part"
        )
        try? FileManager.default.removeItem(at: temporary)
        FileManager.default.createFile(atPath: temporary.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: temporary) else {
            throw LinkError.transport("The file could not be opened for writing.")
        }
        // The part file is temporary in every outcome. Closing the handle
        // before removing it also cleans up a cancellation that raced the
        // last byte.
        defer {
            try? handle.close()
            try? FileManager.default.removeItem(at: temporary)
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

        let channelBox = NIOLockedValueBox<Channel?>(nil)
        let cancelledBox = NIOLockedValueBox(false)
        let connectFuture = bootstrap.connect(host: host, port: Int(port))
        connectFuture.whenComplete { result in
            // Cancellation can happen while the TCP connection is still being
            // made. If it later succeeds, close that channel too.
            let cancelled = cancelledBox.withLockedValue { $0 }
            guard cancelled else { return }
            if case .success(let channel) = result {
                channel.close(promise: nil)
            }
        }

        do {
            try await withTaskCancellationHandler {
                // NIO's ordinary async bridge ignores task cancellation. This
                // variant returns at once when the transfer is cancelled; the
                // completion handler above closes a channel that arrives
                // later.
                let channel = try await connectFuture.getAbandoningOnCancel()
                channelBox.withLockedValue { $0 = channel }
                let cancelled = cancelledBox.withLockedValue { $0 }
                if cancelled || Task.isCancelled {
                    channel.close(promise: nil)
                    throw CancellationError()
                }
                try await promise.futureResult.get()
            } onCancel: {
                cancelledBox.withLockedValue { $0 = true }
                let channel = channelBox.withLockedValue { value in
                    defer { value = nil }
                    return value
                }
                channel?.close(promise: nil)
            }
        } catch {
            let channel = channelBox.withLockedValue { value in
                defer { value = nil }
                return value
            }
            channel?.close(promise: nil)
            // A failed connection never reaches the collector, so the promise
            // has to be finished here. Otherwise shutting down the event-loop
            // group reports an unfulfilled promise.
            promise.fail(error)
            try? handle.close()
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }

        // The last byte is in, but the transfer may have been canceled while
        // the task was waiting. A canceled payload never becomes a finished
        // file.
        try Task.checkCancellation()
        let wasCancelled = cancelledBox.withLockedValue { $0 }
        guard wasCancelled == false else {
            try? FileManager.default.removeItem(at: temporary)
            throw CancellationError()
        }

        // The last byte is in. The file takes the name it should have.
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temporary, to: file)
    }
}

/// Keeps the one completion and the cancellation state for an outgoing
/// payload.
///
/// The phone can connect before the user cancels the transfer. The listener
/// is therefore not enough to stop it: the accepted child channel has to be
/// closed as well, and the writer must stop scheduling more bytes.
private final class PayloadSendState: @unchecked Sendable {
    private let lock = NSLock()
    private let promise: EventLoopPromise<Void>
    private var childChannel: Channel?
    private var completed = false
    private var cancelled = false

    init(promise: EventLoopPromise<Void>) {
        self.promise = promise
    }

    /// Remembers the channel the phone connected on.
    ///
    /// A cancellation can arrive before the phone connects. In that case the
    /// channel is closed as soon as it appears.
    func attach(_ channel: Channel) {
        let shouldClose = lock.withLock { () -> Bool in
            guard cancelled || completed else {
                childChannel = channel
                return false
            }
            return true
        }
        if shouldClose {
            channel.close(promise: nil)
        }
    }

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    /// Cancels the transfer and closes the accepted channel.
    func cancel() {
        let result: (channel: Channel?, shouldFail: Bool) = lock.withLock {
            cancelled = true
            guard completed == false else { return (nil, false) }
            completed = true
            let channel = childChannel
            childChannel = nil
            return (channel, true)
        }
        result.channel?.close(promise: nil)
        if result.shouldFail {
            promise.fail(LinkError.transport("The transfer was cancelled."))
        }
    }

    /// Completes the transfer successfully, once.
    func succeed() {
        let shouldComplete = lock.withLock { () -> Bool in
            guard completed == false else { return false }
            completed = true
            childChannel = nil
            return true
        }
        if shouldComplete {
            promise.succeed(())
        }
    }

    /// Completes the transfer with an error, once.
    func fail(_ error: Error) {
        let shouldComplete = lock.withLock { () -> Bool in
            guard completed == false else { return false }
            completed = true
            childChannel = nil
            return true
        }
        if shouldComplete {
            promise.fail(error)
        }
    }
}

/// Sends the bytes of one file.
private final class PayloadWriter: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private let data: Data
    private let onProgress: @Sendable (Int) -> Void
    private let state: PayloadSendState
    private var offset = 0

    init(data: Data, onProgress: @escaping @Sendable (Int) -> Void, state: PayloadSendState) {
        self.data = data
        self.onProgress = onProgress
        self.state = state
    }

    func channelActive(context: ChannelHandlerContext) {
        writeNext(context.channel)
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        state.fail(error)
        context.close(promise: nil)
    }

    /// Writes the next piece, and the one after that, until the file is out.
    private func writeNext(_ channel: Channel) {
        guard state.isCancelled == false else {
            state.fail(LinkError.transport("The transfer was cancelled."))
            channel.close(promise: nil)
            return
        }
        guard offset < data.count else {
            channel.writeAndFlush(ByteBuffer()).whenComplete { _ in
                guard self.state.isCancelled == false else {
                    self.state.fail(LinkError.transport("The transfer was cancelled."))
                    channel.close(promise: nil)
                    return
                }
                self.state.succeed()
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
                guard self.state.isCancelled == false else {
                    self.state.fail(LinkError.transport("The transfer was cancelled."))
                    channel.close(promise: nil)
                    return
                }
                self.onProgress(sent)
                self.writeNext(channel)
            case .failure(let error):
                self.state.fail(error)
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
