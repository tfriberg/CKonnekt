import Foundation
import CKonnektDNS

/// Announces this Mac on the local network.
///
/// The app listens on a TCP port that SwiftNIO owns, so the port is already
/// taken when the service is advertised. Network framework always advertises
/// the port its own listener bound, so the registration goes through the
/// dns_sd API instead.
public final class BonjourAdvertiser: @unchecked Sendable {
    /// Something the advertiser reports.
    public enum Event: Sendable {
        /// The service is on the network.
        case registered
        /// The registration failed.
        case failed(LinkError)
    }

    private let onEvent: @Sendable (Event) -> Void
    private let lock = NSLock()
    private var registration: OpaquePointer?

    /// The TXT record the app advertises.
    ///
    /// The phone reads the device id, name, kind and protocol version from
    /// here. The certificate does not fit in a TXT record, so the phone asks
    /// for it over the socket.
    public struct TXTRecord: Sendable {
        public let id: String
        public let name: String
        public let type: String
        public let protocolVersion: Int

        public init(id: String, name: String, type: String, protocolVersion: Int) {
            self.id = id
            self.name = name
            self.type = type
            self.protocolVersion = protocolVersion
        }

        /// The record in the form Bonjour expects.
        ///
        /// Each entry is a length byte followed by `key=value`. An entry can
        /// be at most 255 bytes long, which is far more than these need.
        public var bytes: [UInt8] {
            var out: [UInt8] = []
            for (key, value) in [
                ("id", id),
                ("name", name),
                ("type", type),
                ("protocol", String(protocolVersion)),
            ] {
                let entry = Array("\(key)=\(value)".utf8)
                out.append(UInt8(entry.count))
                out.append(contentsOf: entry)
            }
            return out
        }
    }

    public init(onEvent: @escaping @Sendable (Event) -> Void) {
        self.onEvent = onEvent
    }

    /// Starts advertising.
    ///
    /// - Parameters:
    ///   - name: The instance name, which the phone reads as the device id.
    ///   - type: The service type, such as `_kdeconnect._udp`.
    ///   - domain: The domain, which is `local.` on a local network.
    ///   - port: The port the app listens on.
    ///   - record: The TXT record.
    public func start(
        name: String,
        type: String = LanProtocol.serviceType,
        domain: String = LanProtocol.domain,
        port: UInt16,
        record: TXTRecord
    ) {
        var txt = record.bytes
        let registration = txt.withUnsafeMutableBufferPointer { buffer in
            CKonnektDNSRegister(
                name,
                type,
                domain,
                port,
                buffer.baseAddress,
                UInt16(buffer.count),
                nil,
                nil
            )
        }

        guard let registration else {
            onEvent(.failed(.transport("The service could not be advertised.")))
            return
        }

        lock.withLock { self.registration = registration }
        onEvent(.registered)
    }

    /// Stops advertising.
    public func stop() {
        let registration = lock.withLock { () -> OpaquePointer? in
            let registration = self.registration
            self.registration = nil
            return registration
        }
        guard let registration else { return }
        CKonnektDNSUnregister(registration)
    }

    /// Changes the TXT record without taking the service off the network.
    ///
    /// The record carries the name this Mac shows on the phone, so it is
    /// changed when the user renames the Mac.
    public func update(record: TXTRecord) {
        let registration = lock.withLock { () -> OpaquePointer? in
            self.registration
        }
        guard let registration else { return }
        var txt = record.bytes
        let result = txt.withUnsafeMutableBufferPointer { buffer in
            CKonnektDNSUpdateRecord(
                registration,
                buffer.baseAddress,
                UInt16(buffer.count)
            )
        }
        if result != 0 {
            DebugLog.write("[CKonnekt] the advertisement could not be updated: \(result)")
        }
    }
}
