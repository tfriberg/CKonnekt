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
        try await startSending(
            source: .memory(data),
            deviceId: deviceId,
            tls: tls,
            pinnedCertificate: pinnedCertificate,
            group: group,
            onProgress: onProgress
        )
    }

    /// Listens for the phone and sends the payload to it.
    ///
    /// A file is read from disk as it goes out, in pieces, so a large file
    /// never has to fit in memory all at once. The file is opened before the
    /// listener is made, so a file that cannot be read is reported at once
    /// instead of when the phone connects.
    public static func startSending(
        source: PayloadSource,
        deviceId: String,
        tls: TLSContext,
        pinnedCertificate: Data?,
        group: EventLoopGroup,
        onProgress: @escaping @Sendable (Int) -> Void
    ) async throws -> Send {
        // The file is opened before the listener is made, so a file that
        // cannot be read is reported at once instead of when the phone
        // connects.
        let file: PayloadFile?
        switch source {
        case .memory:
            file = nil
        case .file(let url, let size):
            file = try PayloadFile(url: url, size: size)
        }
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
                    let writer = PayloadWriter(
                        data: source.memoryData,
                        file: file,
                        onProgress: onProgress,
                        state: state
                    )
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
                // The phone never came, so the writer that would have closed
                // the file was never made.
                file?.close()
            }
            return Send(port: port, finished: promise.futureResult, cancel: cancel)
        }
        file?.close()
        throw lastError ?? LinkError.transport("No free port for the file.")
    }

    /// Opens the payload connection, trying the addresses in turn.
    ///
    /// The phone keeps its payload socket open for ten seconds, waiting for
    /// this connection, so an address that the network turns down for a
    /// moment is tried again rather than lost. A connection that was made is
    /// never tried again: the phone sends the bytes to the first one that
    /// gets in.
    private static func makeConnector(
        bootstrap: ClientBootstrap,
        group: EventLoopGroup,
        hosts: [String],
        port: Int
    ) -> PayloadConnector {
        PayloadConnector(
            bootstrap: bootstrap,
            group: group,
            hosts: hosts,
            port: port
        )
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
        try await receive(
            from: [host],
            port: port,
            size: size,
            deviceId: deviceId,
            tls: tls,
            pinnedCertificate: pinnedCertificate,
            group: group,
            to: file,
            onProgress: onProgress
        )
    }

    /// Fetches a file from the phone, trying the addresses in turn.
    ///
    /// The first address is the one the link already uses, and the second is
    /// the phone's name. The phone keeps its payload socket open for ten
    /// seconds, waiting for this connection, so an address that the network
    /// turns down for a moment is tried again rather than lost.
    public static func receive(
        from hosts: [String],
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
        let connector = makeConnector(
            bootstrap: bootstrap,
            group: group,
            hosts: hosts,
            port: Int(port)
        )
        let connectFuture = connector.start()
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
                // The connector stops here, so no other address is tried
                // after the transfer has been called off.
                connector.cancel()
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

/// Makes the connection to a phone's payload socket.
///
/// Every address is tried twice. The second try comes after a short pause,
/// so a name the network is still looking up, or an address it has not found
/// yet, gets another chance while the phone waits.
private final class PayloadConnector: @unchecked Sendable {
    /// The client that opens the socket.
    private let bootstrap: ClientBootstrap
    /// The event loops the work runs on.
    private let group: EventLoopGroup
    /// The addresses to try, each of them twice.
    private let attempts: [String]
    /// The port the phone listens on.
    private let port: Int
    /// The result of the connection.
    private let promise: EventLoopPromise<Channel>
    /// The state that the connection and the cancellation share.
    private let lock = NSLock()
    /// The last thing that went wrong.
    private var lastError: Error = LinkError.transport("The phone's address is not known.")
    /// True when the connection is done, either way.
    private var isFinished = false

    init(bootstrap: ClientBootstrap, group: EventLoopGroup, hosts: [String], port: Int) {
        self.bootstrap = bootstrap
        self.group = group
        self.attempts = hosts.flatMap { [$0, $0] }
        self.port = port
        self.promise = group.next().makePromise(of: Channel.self)
    }

    /// Starts the connection and gives back its future.
    func start() -> EventLoopFuture<Channel> {
        attempt(0)
        return promise.futureResult
    }

    /// Calls the connection off.
    ///
    /// The phone's own socket is left alone: it closes by itself after its
    /// ten seconds. No other address is tried after this.
    func cancel() {
        guard takeFinish() else { return }
        promise.fail(CancellationError())
    }

    /// Makes one attempt.
    ///
    /// The connection that was made is the one that is kept: the phone sends
    /// the bytes to the first socket that gets in, and a second one would
    /// wait for bytes that never come.
    private func attempt(_ index: Int) {
        guard isStillGoing, index < attempts.count else {
            finish(with: currentError())
            return
        }
        let isSecondTry = index % 2 == 1
        // The connector is held by the closure until the connection is made
        // or has failed. Letting it go would leave the promise unfinished.
        bootstrap.connect(host: attempts[index], port: port).whenComplete { result in
            switch result {
            case .success(let channel):
                if self.takeFinish() {
                    self.promise.succeed(channel)
                } else {
                    // The transfer was called off while the connection was
                    // being made. Nobody is waiting for this socket.
                    channel.close(promise: nil)
                }
            case .failure(let error):
                self.remember(error)
                guard self.isStillGoing else { return }
                if isSecondTry {
                    // The pause is not on the event loop, so a group that is
                    // shutting down is never asked to do anything.
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        self.attempt(index + 1)
                    }
                } else {
                    self.attempt(index + 1)
                }
            }
        }
    }

    /// Marks the connection as done, and says whether this call was the one
    /// that finished it.
    private func takeFinish() -> Bool {
        lock.withLock {
            guard isFinished == false else { return false }
            isFinished = true
            return true
        }
    }

    /// True while the connection may still be made.
    private var isStillGoing: Bool {
        lock.withLock { isFinished == false }
    }

    /// Keeps the last failure, so it can be reported.
    private func remember(_ error: Error) {
        lock.withLock { lastError = error }
    }

    /// The last failure.
    private func currentError() -> Error {
        lock.withLock { lastError }
    }

    /// Finishes the connection with the last failure.
    private func finish(with error: Error) {
        guard takeFinish() else { return }
        promise.fail(error)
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

/// Where the bytes of one payload come from.
///
/// A file is read from disk as it goes out, in pieces, so a large file never
/// has to fit in memory all at once. Small payloads, such as a picture on the
/// clipboard, are already in memory and are handed over as they are.
public enum PayloadSource: Sendable {
    /// The bytes are in memory already.
    case memory(Data)
    /// The bytes are on disk. The size is known, so the phone can be told
    /// how much is coming.
    case file(url: URL, size: Int)

    /// The bytes, when they are in memory.
    var memoryData: Data? {
        switch self {
        case .memory(let data): return data
        case .file: return nil
        }
    }
}

/// An open file that a payload is read from.
///
/// The handle is closed once, whichever way the transfer ends. A read and a
/// close take the same lock, because a read on a closed handle raises an
/// exception instead of failing.
private final class PayloadFile: @unchecked Sendable {
    private let lock = NIOLock()
    private var handle: FileHandle?
    /// How many bytes the file has.
    let size: Int

    init(url: URL, size: Int) throws {
        handle = try FileHandle(forReadingFrom: url)
        self.size = size
    }

    /// Reads the next piece of the file, or nothing when the file is out.
    func read(upToCount count: Int) throws -> Data? {
        try lock.withLock {
            guard let handle else { return nil }
            return try handle.read(upToCount: count)
        }
    }

    /// Closes the file. The second call does nothing.
    func close() {
        let handle = lock.withLock { () -> FileHandle? in
            let open = self.handle
            self.handle = nil
            return open
        }
        try? handle?.close()
    }
}

/// Sends the bytes of one file.
private final class PayloadWriter: ChannelDuplexHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    /// The bytes, when they are in memory.
    private let data: Data?
    /// The file the bytes are read from, when they are not in memory.
    private let file: PayloadFile?
    /// How many bytes the payload has.
    private let size: Int
    private let onProgress: @Sendable (Int) -> Void
    private let state: PayloadSendState
    private var offset = 0

    init(
        data: Data?,
        file: PayloadFile?,
        onProgress: @escaping @Sendable (Int) -> Void,
        state: PayloadSendState
    ) {
        self.data = data
        self.file = file
        self.size = data?.count ?? file?.size ?? 0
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

    /// The file is closed when the channel goes, however it goes.
    func channelInactive(context: ChannelHandlerContext) {
        file?.close()
        context.fireChannelInactive()
    }

    /// Writes the next piece, and the one after that, until the file is out.
    private func writeNext(_ channel: Channel) {
        guard state.isCancelled == false else {
            state.fail(LinkError.transport("The transfer was cancelled."))
            channel.close(promise: nil)
            return
        }
        guard offset < size else {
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
        let chunk: Data
        do {
            chunk = try nextChunk()
        } catch {
            state.fail(LinkError.transport("The file could not be read: \(error.localizedDescription)"))
            channel.close(promise: nil)
            return
        }
        guard chunk.isEmpty == false else {
            // The file is shorter than the size the phone was told, so the
            // phone would wait for bytes that never come.
            state.fail(LinkError.transport("The file was shorter than the size that was announced."))
            channel.close(promise: nil)
            return
        }
        var buffer = channel.allocator.buffer(capacity: chunk.count)
        buffer.writeBytes(chunk)
        offset += chunk.count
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

    /// The next piece of the payload.
    ///
    /// A payload in memory is cut out of it. A payload on disk is read from
    /// the disk, so only one piece is ever in memory.
    private func nextChunk() throws -> Data {
        if let data {
            let end = min(offset + PayloadTransfer.chunkSize, data.count)
            return data.subdata(in: offset..<end)
        }
        return try file?.read(upToCount: PayloadTransfer.chunkSize) ?? Data()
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
