import Foundation
import CKonnektDNS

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
    /// Which browse is the current one.
    ///
    /// The callbacks of a browse that was stopped belong to a search that
    /// is over, and they are dropped. A browse that is started again gets a
    /// new number, so the answers of the old one cannot be mistaken for
    /// the answers of the new one.
    private var generation: UInt64 = 0
    /// What the browse answers with.
    ///
    /// The browse is a C callback, and a C callback carries nothing with
    /// it. The context is the way the number of the browse is carried back
    /// to the answers that come from it.
    private var context: BrowseContext?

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
        DebugLog.write("[CKonnekt] browse starts for \(LanProtocol.serviceType)")
        let generation = lock.withLock { () -> UInt64 in
            self.generation += 1
            return self.generation
        }
        let browseContext = BrowseContext(discovery: self, generation: generation)
        let contextPointer = Unmanaged.passUnretained(browseContext).toOpaque()
        let browse = CKonnektDNSBrowseServices(
            LanProtocol.serviceType,
            LanProtocol.domain,
            contextPointer,
            { context, event, name, host, port, txt, txtLength in
                guard let context else { return }
                let answer = Unmanaged<BrowseContext>.fromOpaque(context).takeUnretainedValue()
                // A browse that was stopped has nothing to say.
                guard answer.discovery.isCurrent(answer.generation) else { return }
                answer.discovery.serviceFound(
                    event: event,
                    name: name.map { String(cString: $0) },
                    host: host.map { String(cString: $0) },
                    port: port,
                    txt: txt,
                    txtLength: txtLength
                )
            },
            { _, error in
                DebugLog.write("[CKonnekt] browse error: \(error)")
            }
        )

        guard let browse else {
            onEvent(.failure(.transport("The search for phones could not be started.")))
            return
        }
        lock.withLock {
            self.browse = browse
            self.context = browseContext
        }
    }

    /// Stops looking for phones.
    public func stop() {
        let browse = lock.withLock { () -> OpaquePointer? in
            // The browse that is stopped is over, and its late answers are
            // no longer wanted.
            generation += 1
            let browse = self.browse
            self.browse = nil
            self.context = nil
            self.known = [:]
            return browse
        }
        guard let browse else { return }
        CKonnektDNSBrowseStop(browse)
    }

    /// Looks for the phones on the network again.
    ///
    /// The browse is started afresh, so the search asks the network a new
    /// question instead of waiting for the next announcement. A phone that
    /// was asleep when the app started is found this way.
    public func restart() {
        DebugLog.write("[CKonnekt] browse starts again for \(LanProtocol.serviceType)")
        stop()
        start()
    }

    /// Whether the browse that answers with this number is the current one.
    private func isCurrent(_ generation: UInt64) -> Bool {
        lock.withLock { self.generation == generation }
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

        if event == CKonnektDNSBrowseRemoved.rawValue {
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
            port: port,
            // The browse answers with the name the phone announces. The
            // phone's address is not part of the answer, and the name is
            // what tells the Mac where the phone is when its address has
            // changed.
            hostName: host ?? ""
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
                "[CKonnekt] found \(device.id) \(device.name) at \(device.host):\(device.port)"
            )
            onEvent(.found(device))
        case .addressChanged:
            // The address of a phone can arrive after its identity, because
            // the record that holds the address sometimes goes stale.
            DebugLog.write(
                "[CKonnekt] address for \(device.id) is now \(device.host):\(device.port)"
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

/// What a browse answers with.
///
/// The browse is a C callback, and a C callback carries nothing with it.
/// The context is the way the number of the browse is carried back to the
/// answers that come from it, so the answers of a browse that was stopped
/// can be told apart from the answers of the browse that is running.
private final class BrowseContext {
    /// The discovery the browse belongs to.
    let discovery: PeerDiscovery
    /// The number of the browse.
    let generation: UInt64

    init(discovery: PeerDiscovery, generation: UInt64) {
        self.discovery = discovery
        self.generation = generation
    }
}
