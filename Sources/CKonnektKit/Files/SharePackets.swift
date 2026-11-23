import Foundation

/// A file on its way to or from the phone.
///
/// The packet carries only the routing information. The bytes go over a
/// second TLS socket, which the receiver opens on the port in
/// `payloadTransferInfo`.
public struct ShareRequest: Sendable, Equatable {
    /// The name the file will have on the other side.
    public let filename: String
    /// How many bytes are coming.
    public let size: Int?
    /// The port the receiver connects to for the bytes.
    public let port: UInt16?
    /// Text the phone shared, when the packet is not a file.
    public let text: String?
    /// True when the phone wants the file opened after it lands.
    public let isOpen: Bool

    public init(filename: String, size: Int? = nil, port: UInt16? = nil, text: String? = nil, isOpen: Bool = false) {
        self.filename = filename
        self.size = size
        self.port = port
        self.text = text
        self.isOpen = isOpen
    }

    /// A file going to the phone.
    ///
    /// The port is the one this Mac listens on for the payload socket. The
    /// phone takes the address from the link it already has, so only the
    /// port has to be sent.
    public static func file(filename: String, size: Int, port: UInt16) -> NetworkPacket {
        var packet = NetworkPacket(
            type: .shareRequest,
            body: ["filename": .string(filename)],
            payloadSize: size,
            payloadTransferInfo: ["port": .number(Double(port))]
        )
        packet["open"] = .bool(false)
        return packet
    }

    /// Reads a `kdeconnect.share.request`.
    public static func parse(_ packet: NetworkPacket) -> ShareRequest? {
        guard packet.type == NetworkPacket.PacketType.shareRequest.rawValue else { return nil }
        let filename = packet.string("filename") ?? ""
        let text = packet.string("text")
        guard filename.isEmpty == false || text?.isEmpty == false else { return nil }

        let port = packet.payloadTransferInfo?["port"]?.numberValue.map { UInt16($0) }
        return ShareRequest(
            filename: filename,
            size: packet.payloadSize,
            port: port,
            text: text,
            isOpen: packet.bool("open") ?? false
        )
    }
}

/// How far along a transfer is, as the phone reports it.
public struct ShareProgress: Sendable, Equatable {
    /// The phone's id for the transfer, when it sends one.
    public let transferId: String
    /// How many bytes have gone.
    public let bytes: Int
    /// How many bytes there are, when the phone says.
    public let total: Int?

    public init(transferId: String = "", bytes: Int, total: Int? = nil) {
        self.transferId = transferId
        self.bytes = bytes
        self.total = total
    }

    /// Reads a `kdeconnect.share.request.update`.
    ///
    /// The phone names the fields slightly differently between versions, so
    /// each is looked up under the names that have been seen.
    public static func parse(_ packet: NetworkPacket) -> ShareProgress? {
        guard packet.type == NetworkPacket.PacketType.shareRequestUpdate.rawValue else { return nil }
        let bytes = packet.int("progress") ?? packet.int("bytesSent") ?? packet.int("bytesTransferred")
        guard let bytes else { return nil }
        let total = packet.int("payloadSize") ?? packet.int("total")
        let id = packet.string("transferId") ?? packet.int("transferId").map(String.init) ?? ""
        return ShareProgress(transferId: id, bytes: bytes, total: total)
    }
}

/// The names a file may not take on this Mac.
public enum TransferFilename {
    /// A safe name for a file that came from the phone.
    ///
    /// The name is the phone's, with any folder part removed, so a phone
    /// cannot write outside the folder the user chose.
    public static func safe(_ name: String) -> String {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let cleaned = last.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." { return "Untitled" }
        return cleaned
    }

    /// A name that is not already taken in `folder`.
    ///
    /// A second file with the same name gets " 2" before its extension,
    /// the way Finder does it.
    public static func unique(_ name: String, in folder: URL, exists: ((String) -> Bool)? = nil) -> String {
        let taken: (String) -> Bool = exists ?? {
            FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
        }
        guard taken(name) else { return name }
        let url = URL(fileURLWithPath: name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        for index in 2...999 {
            let candidate = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            if taken(candidate) == false { return candidate }
        }
        return name
    }
}
