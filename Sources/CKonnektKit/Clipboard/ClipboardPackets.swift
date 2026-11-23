import Foundation

/// The clipboard packets, and the rule that keeps the two sides from
/// echoing the same text back and forth.
public enum ClipboardPackets {
    /// Text copied on the Mac, on its way to the phone.
    public static func text(_ content: String) -> NetworkPacket {
        var packet = NetworkPacket(type: .clipboard)
        packet["content"] = .string(content)
        return packet
    }

    /// The packet the phone sends when the clipboard plugin comes up.
    ///
    /// `send` tells the phone to push its current clipboard, so the two sides
    /// start in step.
    public static func connect(send: Bool = false) -> NetworkPacket {
        var packet = NetworkPacket(type: .clipboardConnect)
        packet["send"] = .bool(send)
        return packet
    }

    /// True when the packet asks the other side for its clipboard.
    ///
    /// The request is the connect packet with `send` turned on. The answer is
    /// the same text packet the user would send by hand, so the phone can
    /// paste it.
    public static func asksForClipboard(in packet: NetworkPacket) -> Bool {
        packet.bool("send") == true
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
