import CryptoKit
import Foundation
import Security

/// The certificate this Mac presents to a phone, and the ones it accepts.
///
/// The phone pins the certificate it sees when pairing and refuses a device
/// that later shows a different one. The same rule applies here: a peer's
/// certificate is remembered by device id and compared byte for byte.
///
/// The files live in the app's own folder under Application Support, with
/// owner-only permissions. The login keychain was the first choice, but an
/// item there asks the user for permission every time the app is rebuilt,
/// because an ad hoc signature changes with every build. A file that only
/// the user can read never asks anything.
public final class CertificateStore: @unchecked Sendable {
    /// This Mac's own identity.
    public struct HostIdentity: Sendable {
        /// The device id. The phone checks that the certificate's common name
        /// is the same, so the two must agree.
        public let deviceId: String
        /// The certificate in DER form.
        public let certificateData: Data
        /// The private key in SEC1 DER form, which is what BoringSSL reads.
        public let privateKeyData: Data
        /// The private key itself.
        public let privateKey: P256.Signing.PrivateKey

        public init(
            deviceId: String,
            certificateData: Data,
            privateKeyData: Data,
            privateKey: P256.Signing.PrivateKey
        ) {
            self.deviceId = deviceId
            self.certificateData = certificateData
            self.privateKeyData = privateKeyData
            self.privateKey = privateKey
        }
    }

    /// The folder the credentials live in.
    ///
    /// It is `~/Library/Application Support/OsxConnect/credentials`.
    public static func defaultDirectory() -> URL {
        URL.applicationSupportDirectory
            .appending(path: "OsxConnect", directoryHint: .isDirectory)
            .appending(path: "credentials", directoryHint: .isDirectory)
    }

    /// The name of the file that holds this Mac's own identity.
    private static let identityFile = "identity.json"
    /// The name of the folder that holds the pinned certificates.
    private static let peersFolder = "peers"

    private let lock = NSLock()
    private var cachedHostIdentity: HostIdentity?
    private var cachedPeerCertificates: [String: Data] = [:]
    private let directory: URL

    /// The shared store.
    public static let shared = CertificateStore()

    /// - Parameter directory: Where the credentials are kept. The tests
    ///   point this at a folder of their own.
    public init(directory: URL = CertificateStore.defaultDirectory()) {
        self.directory = directory
    }

    /// This Mac's own identity, generated on first use.
    ///
    /// The identity stays between launches, so the phone keeps recognising us.
    public func hostIdentity() throws -> HostIdentity {
        lock.lock()
        defer { lock.unlock() }

        if let cachedHostIdentity {
            return cachedHostIdentity
        }
        if let stored = loadHostIdentity() {
            cachedHostIdentity = stored
            return stored
        }

        let created = try makeHostIdentity()
        cachedHostIdentity = created
        return created
    }

    /// The certificate we saw for a peer, if we have pinned one.
    public func pinnedCertificate(for deviceId: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cachedPeerCertificates[deviceId] { return cached }
        guard let loaded = loadPinnedCertificate(deviceId: deviceId) else { return nil }
        // Keep it, so the file is only read once per device.
        cachedPeerCertificates[deviceId] = loaded
        return loaded
    }

    /// Remembers the certificate a peer presented.
    ///
    /// A second certificate for a known device is refused. That is the check
    /// that stops a different device from taking over a paired id.
    public func pin(_ certificate: Data, for deviceId: String) throws {
        lock.lock()
        defer { lock.unlock() }

        if let existing = cachedPeerCertificates[deviceId] ?? loadPinnedCertificate(deviceId: deviceId),
           existing != certificate
        {
            throw CertificateError.certificateChanged(deviceId: deviceId)
        }

        cachedPeerCertificates[deviceId] = certificate
        try savePinnedCertificate(certificate, deviceId: deviceId)
    }

    /// Forgets a peer's certificate.
    public func removePinnedCertificate(for deviceId: String) {
        lock.lock()
        defer { lock.unlock() }
        cachedPeerCertificates[deviceId] = nil
        try? FileManager.default.removeItem(at: peerFile(deviceId))
    }

    // MARK: - Building the host identity

    private func makeHostIdentity() throws -> HostIdentity {
        let deviceId = DeviceId.generate()
        let privateKey = P256.Signing.PrivateKey()

        // The certificate is built from the public key, so the two match.
        let identity = SelfSignedCertificate.make(commonName: deviceId, privateKey: privateKey)
        let privateKeyData = KeyMaterial.sec1PrivateKeyDER(privateKey)

        let host = HostIdentity(
            deviceId: deviceId,
            certificateData: identity.certificateData,
            privateKeyData: privateKeyData,
            privateKey: privateKey
        )
        try saveHostIdentity(host)
        return host
    }

    // MARK: - The files

    /// The stored form of the host identity.
    private struct StoredIdentity: Codable {
        let version: Int
        let deviceId: String
        let certificate: String
        let privateKey: String
    }

    /// The file that holds this Mac's identity.
    private var identityFile: URL {
        directory.appending(path: Self.identityFile)
    }

    /// The file that holds the certificate of one peer.
    private func peerFile(_ deviceId: String) -> URL {
        directory
            .appending(path: Self.peersFolder, directoryHint: .isDirectory)
            .appending(path: "\(deviceId).der")
    }

    private func loadHostIdentity() -> HostIdentity? {
        guard let data = try? Data(contentsOf: identityFile),
              let stored = try? JSONDecoder().decode(StoredIdentity.self, from: data),
              stored.version == 1,
              let certificateData = Data(base64Encoded: stored.certificate),
              let rawKey = Data(base64Encoded: stored.privateKey),
              let privateKey = try? P256.Signing.PrivateKey(rawRepresentation: rawKey)
        else { return nil }

        return HostIdentity(
            deviceId: stored.deviceId,
            certificateData: certificateData,
            privateKeyData: KeyMaterial.sec1PrivateKeyDER(privateKey),
            privateKey: privateKey
        )
    }

    private func saveHostIdentity(_ identity: HostIdentity) throws {
        let stored = StoredIdentity(
            version: 1,
            deviceId: identity.deviceId,
            certificate: identity.certificateData.base64EncodedString(),
            privateKey: identity.privateKey.rawRepresentation.base64EncodedString()
        )
        let data = try JSONEncoder().encode(stored)
        try write(data, to: identityFile)
    }

    private func loadPinnedCertificate(deviceId: String) -> Data? {
        try? Data(contentsOf: peerFile(deviceId))
    }

    private func savePinnedCertificate(_ certificate: Data, deviceId: String) throws {
        try write(certificate, to: peerFile(deviceId))
    }

    /// Writes a file that only the user can read.
    ///
    /// The write goes to a temporary file first and is then moved into place,
    /// so a crash halfway through never leaves half an identity behind.
    private func write(_ data: Data, to url: URL) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )
        // The folder holds the private key, so only the user may read it.
        // The attributes are set every time, because a folder that already
        // exists keeps the permissions it was made with.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: folder.path
        )

        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// What can go wrong with a certificate.
public enum CertificateError: LocalizedError {
    /// The certificate could not be made usable.
    case certificateNotUsable
    /// The credentials could not be written.
    case storageFailure(String)
    /// A paired device showed a different certificate than before.
    case certificateChanged(deviceId: String)

    public var errorDescription: String? {
        switch self {
        case .certificateNotUsable:
            "The certificate could not be created."
        case .storageFailure(let reason):
            "The certificate could not be saved: \(reason)"
        case .certificateChanged:
            "This device showed a different certificate than before."
        }
    }
}
