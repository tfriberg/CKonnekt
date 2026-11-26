import Foundation

/// The clipboard packets, and the rule that keeps the two sides from
/// echoing the same text back and forth.
public enum ClipboardPackets {
    /// Text copied on the Mac, on its way to the phone.
    ///
    /// This is the packet that works on every Android release, including
    /// GrapheneOS. It does not require the phone to watch its clipboard in
    /// the background: receiving the packet writes the value directly.
    public static func text(_ content: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .clipboard)
        packet["content"] = .string(content)
        return packet
    }

    /// The packet that carries the current clipboard when a link comes up.
    ///
    /// KDE Connect's desktop and Android clients both use the same fields:
    /// `content` and a `timestamp` in milliseconds since the epoch. A zero
    /// timestamp means that the update time is unknown.
    public static func connect(content: String? = nil, timestamp: Int64? = nil) -> NetworkPacket {
        var packet = NetworkPacket(type: .clipboardConnect)
        if let content {
            packet["content"] = .string(content)
        }
        if let timestamp {
            packet["timestamp"] = .number(Double(timestamp))
        }
        return packet
    }

    /// An image on the Mac clipboard, on its way to the phone.
    ///
    /// The bytes travel over a second TLS socket, the same way a shared
    /// file does. The packet names the file and the port to come to.
    public static func file(filename: String, size: Int, port: UInt16) -> NetworkPacket {
        NetworkPacket(
            type: .clipboardFile,
            body: ["filename": .string(filename)],
            payloadSize: size,
            payloadTransferInfo: ["port": .number(Double(port))]
        )
    }

    /// The clipboard and update time in a connect packet.
    public struct Connect: Sendable, Equatable {
        /// The clipboard value, when the packet has one.
        public let content: String?
        /// When the clipboard was last changed, in epoch milliseconds.
        public let timestamp: Int64?

        public init(content: String? = nil, timestamp: Int64? = nil) {
            self.content = content
            self.timestamp = timestamp
        }
    }

    /// Reads the clipboard and update time from a connect packet.
    public static func connect(in packet: NetworkPacket) -> Connect {
        Connect(
            content: packet.string("content"),
            timestamp: packet.double("timestamp").map { Int64($0) }
        )
    }

    /// The text in a clipboard packet, or nil when it carries none.
    ///
    /// An empty clipboard is a real thing on the phone, and it is not worth
    /// sending to the Mac.
    public static func text(in packet: NetworkPacket) -> String? {
        guard let content = packet.string("content"), content.isEmpty == false else { return nil }
        return content
    }
}

/// Keeps the clipboard sync from bouncing a text back to where it came from.
///
/// Writing the phone's text to the Mac pasteboard changes `changeCount`, and
/// a monitor that only looks at `changeCount` would send it straight back.
/// The count of the write the app made is remembered, and that one change is
/// not sent.
public struct ClipboardSync: Sendable, Equatable {
    /// The pasteboard change count of the last write the app made, if any.
    public private(set) var writtenChangeCount: Int?

    public init(writtenChangeCount: Int? = nil) {
        self.writtenChangeCount = writtenChangeCount
    }

    /// Records a write the app made, so its change is not sent back.
    public mutating func rememberWrite(changeCount: Int) {
        writtenChangeCount = changeCount
    }

    /// True when a change on the pasteboard came from somewhere else.
    public func shouldSend(changeCount: Int) -> Bool {
        changeCount != writtenChangeCount
    }

    /// Forgets the last write, when the pasteboard has moved on.
    public mutating func forgetIfStale(changeCount: Int) {
        if writtenChangeCount != changeCount { writtenChangeCount = nil }
    }
}
