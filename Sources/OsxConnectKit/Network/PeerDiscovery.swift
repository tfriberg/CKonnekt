import Foundation
import OsxConnectDNS

/// Finds the phones on the local network.
///
/// The search goes through the Bonjour API directly. The app advertises
/// itself the same way, so one API does both halves of the job. It also
/// keeps working on a Mac where the local network privacy check has not been
/// answered, which is where a Network framework browse stops before it sends
/// a query.
///
/// A UDP identity packet on port 1716 is the fallback, for the networks where
/// multicast does not get through. That one lives in `UdpDiscovery`.
public final class PeerDiscovery: @unchecked Sendable {
    /// Something the discovery reports.
    public enum Event: Sendable {
        /// A phone is on the network.
        case found(DiscoveredDevice)
        /// A phone is gone.
        case lost(id: String)
        /// Something went wrong.
        case failure(LinkError)
    }

    private let ownDeviceId: String
    private let onEvent: @Sendable (Event) -> Void

    private let lock = NSLock()
    private var browse: OpaquePointer?
    private var known: [String: DiscoveredDevice] = [:]

    public init(
        ownDeviceId: String,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.ownDeviceId = ownDeviceId
        self.onEvent = onEvent
    }

    // MARK: - Lifecycle

    /// Starts looking for phones.
    public func start() {
        DebugLog.write("[OsxConnect] browse starts for \(LanProtocol.serviceType)")
        let context = Unmanaged.passUnretained(self).toOpaque()
        let browse = OsxConnectDNSBrowseServices(
            LanProtocol.serviceType,
            LanProtocol.domain,
            context,
            { context, event, name, host, port, txt, txtLength in
                guard let context else { return }
                let discovery = Unmanaged<PeerDiscovery>.fromOpaque(context)
                    .takeUnretainedValue()
                discovery.serviceFound(
                    event: event,
                    name: name.map { String(cString: $0) },
                    host: host.map { String(cString: $0) },
                    port: port,
                    txt: txt,
                    txtLength: txtLength
                )
            },
            { _, error in
                DebugLog.write("[OsxConnect] browse error: \(error)")
            }
        )

        guard let browse else {
            onEvent(.failure(.transport("The search for phones could not be started.")))
            return
        }
        lock.withLock { self.browse = browse }
    }

    /// Stops looking for phones.
    public func stop() {
        let browse = lock.withLock { () -> OpaquePointer? in
            let browse = self.browse
            self.browse = nil
            self.known = [:]
            return browse
        }
        guard let browse else { return }
        OsxConnectDNSBrowseStop(browse)
    }

    // MARK: - What the browse found

    /// Handles one service from the browse.
    ///
    /// The callbacks come from the Bonjour queue, so the state is behind a
    /// lock and the findings are handed on.
    private func serviceFound(
        event: Int32,
        name: String?,
        host: String?,
        port: UInt16,
        txt: UnsafePointer<UInt8>?,
        txtLength: UInt16
    ) {
        guard let name else { return }

        if event == OsxConnectDNSBrowseRemoved.rawValue {
            // The service went away.
            let wasKnown = lock.withLock { () -> Bool in
                known.removeValue(forKey: name) != nil
            }
            if wasKnown {
                onEvent(.lost(id: name))
            }
            return
        }

        guard name != ownDeviceId else { return }

        // The TXT record holds the details. A record without a protocol
        // version means an old device, which is reported as version zero.
        let entries = Self.parseTXTRecord(bytes: txt, length: txtLength)
        let details = LanProtocol.TXTRecord(txtRecord: entries)

        let device = DiscoveredDevice(
            id: details?.id ?? name,
            name: details?.name ?? name,
            type: details?.type ?? "unknown",
            protocolVersion: details?.protocolVersion ?? 0,
            host: host ?? "",
            port: port
        )

        // What changed about the device, if anything.
        let change = lock.withLock { () -> DeviceSighting.Change in
            let previous = known[device.id]
            known[device.id] = device
            return DeviceSighting.change(previous: previous, current: device)
        }

        switch change {
        case .new:
            DebugLog.write(
                "[OsxConnect] found \(device.id) \(device.name) at \(device.host):\(device.port)"
            )
            onEvent(.found(device))
        case .addressChanged:
            // The address of a phone can arrive after its identity, because
            // the record that holds the address sometimes goes stale.
            DebugLog.write(
                "[OsxConnect] address for \(device.id) is now \(device.host):\(device.port)"
            )
            onEvent(.found(device))
        case .unchanged:
            break
        }
    }

    /// Reads the TXT record.
    ///
    /// The record is a list of entries. Each entry starts with a length byte,
    /// and the bytes after it are `key=value`.
    private static func parseTXTRecord(
        bytes: UnsafePointer<UInt8>?,
        length: UInt16
    ) -> [String: String] {
        guard let bytes, length > 0 else { return [:] }
        var entries: [String: String] = [:]
        var index = 0
        let count = Int(length)
        while index < count {
            let size = Int(bytes[index])
            index += 1
            guard size > 0, index + size <= count else { break }
            let slice = UnsafeBufferPointer(start: bytes + index, count: size)
            index += size
            let text = String(decoding: slice, as: UTF8.self)
            guard let separator = text.firstIndex(of: "=") else { continue }
            let key = String(text[text.startIndex..<separator])
            let value = String(text[text.index(after: separator)...])
            entries[key] = value
        }
        return entries
    }
}
