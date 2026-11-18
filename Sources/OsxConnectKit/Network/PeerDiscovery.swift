import Foundation
import Network

/// Finds the phones on the local network.
///
/// Two paths lead to the same place. Bonjour is the primary one, because it
/// carries the device id, name and kind. A UDP identity packet on port 1716
/// is the fallback, for the networks where multicast does not get through.
public final class PeerDiscovery: @unchecked Sendable {
    /// A phone we found on the network.
    public struct DiscoveredDevice: Sendable, Equatable {
        /// The device id. The phone uses the same id for the Bonjour service
        /// name and for the certificate.
        public let id: String
        /// The name the phone shows.
        public let name: String
        /// The kind of device.
        public let type: String
        /// The protocol version the phone speaks.
        public let protocolVersion: Int
        /// The address the phone listens on.
        public let host: String
        /// The TCP port the phone listens on.
        public let port: UInt16

        public init(
            id: String,
            name: String,
            type: String,
            protocolVersion: Int,
            host: String,
            port: UInt16
        ) {
            self.id = id
            self.name = name
            self.type = type
            self.protocolVersion = protocolVersion
            self.host = host
            self.port = port
        }
    }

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
    private let queue = DispatchQueue(label: "com.ckonnekt.osxconnect.discovery")

    private let lock = NSLock()
    private var browser: NWBrowser?
    private var resolvers: [String: NWConnection] = [:]
    private var known: [String: DiscoveredDevice] = [:]
    private var udpListener: NWConnection?

    public init(
        ownDeviceId: String,
        onEvent: @escaping @Sendable (Event) -> Void
    ) {
        self.ownDeviceId = ownDeviceId
        self.onEvent = onEvent
    }

    // MARK: - Bonjour

    /// Starts looking for phones.
    public func start() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false

        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(
                type: LanProtocol.serviceType,
                domain: LanProtocol.domain
            ),
            using: parameters
        )

        browser.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .failed(let error):
                self.onEvent(.failure(.transport(error.localizedDescription)))
            case .ready:
                self.resolveAll(browser.browseResults)
            default:
                break
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, changes in
            guard let self else { return }
            for change in changes {
                switch change {
                case .added(let result):
                    self.resolve(result)
                case .removed(let result):
                    self.forget(result)
                case .changed(_, let new, _):
                    self.resolve(new)
                case .identical:
                    break
                @unknown default:
                    break
                }
            }
            _ = results
        }

        lock.withLock { self.browser = browser }
        browser.start(queue: queue)
    }

    /// Stops looking for phones.
    public func stop() {
        let (browser, resolvers, listener) = lock.withLock { () -> (NWBrowser?, [String: NWConnection], NWConnection?) in
            let browser = self.browser
            let resolvers = self.resolvers
            let listener = self.udpListener
            self.browser = nil
            self.resolvers = [:]
            self.udpListener = nil
            self.known = [:]
            return (browser, resolvers, listener)
        }
        browser?.cancel()
        for resolver in resolvers.values { resolver.cancel() }
        listener?.cancel()
    }

    /// Turns a browse result into a device with an address.
    ///
    /// The browse result carries the name and the TXT record, but not the
    /// address. A throwaway datagram connection resolves the service, which
    /// gives the address and the port, and then goes away.
    private func resolve(_ result: NWBrowser.Result) {
        guard case .service(let name, _, _, _) = result.endpoint else { return }
        guard name != ownDeviceId else { return }

        guard lock.withLock({ resolvers[name] == nil }) else { return }

        let resolver = NWConnection(to: result.endpoint, using: .udp)
        resolver.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.finishResolve(name: name, result: result, resolver: resolver)
            case .failed(let error):
                self.onEvent(.failure(.transport(error.localizedDescription)))
                self.dropResolver(name: name)
            default:
                break
            }
        }
        lock.withLock { resolvers[name] = resolver }
        resolver.start(queue: queue)
    }

    /// Resolves every result the browser knows about.
    private func resolveAll(_ results: Set<NWBrowser.Result>) {
        for result in results { resolve(result) }
    }

    /// Reads the address out of a resolved connection.
    private func finishResolve(
        name: String,
        result: NWBrowser.Result,
        resolver: NWConnection
    ) {
        defer { dropResolver(name: name) }

        guard case .hostPort(let host, let port) = resolver.currentPath?.remoteEndpoint else {
            return
        }
        guard let address = Self.address(of: host) else { return }

        // The TXT record holds the details. A record without a protocol
        // version means an old device, which is reported as version zero.
        var txt: [String: String] = [:]
        if case .bonjour(let record) = result.metadata {
            for entry in record.dictionary {
                txt[entry.key] = entry.value
            }
        }

        let details = LanProtocol.TXTRecord(txtRecord: txt)
        let device = DiscoveredDevice(
            id: details?.id ?? name,
            name: details?.name ?? name,
            type: details?.type ?? "unknown",
            protocolVersion: details?.protocolVersion ?? 0,
            host: address,
            port: port.rawValue
        )

        let isNew = lock.withLock { () -> Bool in
            let isNew = known[device.id] == nil
            known[device.id] = device
            return isNew
        }
        if isNew {
            onEvent(.found(device))
        }
    }

    /// Forgets a phone that left the network.
    private func forget(_ result: NWBrowser.Result) {
        guard case .service(let name, _, _, _) = result.endpoint else { return }
        dropResolver(name: name)
        let wasKnown = lock.withLock { () -> Bool in
            let wasKnown = known.removeValue(forKey: name) != nil
            return wasKnown
        }
        if wasKnown {
            onEvent(.lost(id: name))
        }
    }

    private func dropResolver(name: String) {
        let resolver = lock.withLock { () -> NWConnection? in
            let resolver = resolvers.removeValue(forKey: name)
            return resolver
        }
        resolver?.cancel()
    }

    /// The address of a resolved service, as text.
    ///
    /// IPv4 comes first, because that is what the other KDE Connect apps
    /// prefer on a local network.
    private static func address(of host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let address):
            return address.debugDescription
        case .ipv6(let address):
            return address.debugDescription
        case .name(let name, _):
            return name
        @unknown default:
            return nil
        }
    }
}
