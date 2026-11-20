import Foundation

/// Reads packets from a stream of bytes.
///
/// The wire format is one JSON object per line, so the reader waits for a
/// newline before it decodes. A line longer than the protocol allows is
/// dropped rather than buffered forever.
public struct PacketReader {
    /// The largest line the reader accepts.
    public static let maximumLineLength = 512 * 1024

    private var buffer = Data()

    public init() {}

    /// Feeds bytes in and returns every complete packet they finish.
    public mutating func append(_ data: Data) -> [NetworkPacket] {
        buffer.append(data)
        var packets: [NetworkPacket] = []

        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty else { continue }
            if let packet = NetworkPacket.parse(Data(line)) {
                packets.append(packet)
            }
        }

        // A line that grows past the limit is a broken stream. Drop it so the
        // reader can recover on the next newline.
        if buffer.count > Self.maximumLineLength {
            DebugLog.write("[OsxConnect] a packet of more than \(Self.maximumLineLength) bytes was dropped")
            buffer.removeAll(keepingCapacity: true)
        }

        return packets
    }

    /// The bytes not yet part of a complete packet.
    public var pending: Data { buffer }

    /// Throws away anything half-read.
    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
    }
}

/// Writes packets to a stream of bytes.
public enum PacketWriter {
    /// The bytes for one packet, newline included.
    public static func encode(_ packet: NetworkPacket) -> Data {
        packet.serialized
    }
}
