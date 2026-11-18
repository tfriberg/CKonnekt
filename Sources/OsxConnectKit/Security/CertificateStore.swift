import CryptoKit
import Foundation
import Security

/// The certificate this Mac presents to a phone, and the ones it accepts.
///
/// The phone pins the certificate it sees when pairing and refuses a device
/// that later shows a different one. The same rule applies here: a peer's
/// certificate is remembered by device id and compared byte for byte.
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

    /// The keychain service the app's items live under.
    private static let service = "com.ckonnekt.osxconnect"
    /// The account name for the host identity.
    private static let hostAccount = "host-identity"
    /// The label for our own certificate in the keychain.
    public static let hostCertificateLabel = "OsxConnect Host Certificate"
    /// The label for a peer's pinned certificate in the keychain.
    public static func peerLabel(deviceId: String) -> String {
        "OsxConnect Peer \(deviceId)"
    }

    private let lock = NSLock()
    private var cachedHostIdentity: HostIdentity?
    private var cachedPeerCertificates: [String: Data] = [:]

    /// The shared store.
    public static let shared = CertificateStore()

    public init() {}

    /// This Mac's own identity, generated on first use.
    ///
    /// The identity stays in the keychain between launches, so the phone
    /// keeps recognising us.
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
        // Keep it, so the keychain is only asked once per device.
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
        let query: [CFString: Any] = [
            kSecClass: kSecClassCertificate,
            kSecAttrLabel: Self.peerLabel(deviceId: deviceId),
        ]
        SecItemDelete(query as CFDictionary)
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

    // MARK: - Keychain

    /// The stored form of the host identity.
    private struct StoredIdentity: Codable {
        let version: Int
        let deviceId: String
        let certificate: String
        let privateKey: String
    }

    private func loadHostIdentity() -> HostIdentity? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.service,
            kSecAttrAccount: Self.hostAccount,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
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

        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.service,
            kSecAttrAccount: Self.hostAccount,
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw CertificateError.keychainFailure(status: updateStatus)
        }

        var add = query
        add.merge(attributes) { _, new in new }
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw CertificateError.keychainFailure(status: addStatus)
        }
    }

    private func loadPinnedCertificate(deviceId: String) -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassCertificate,
            kSecAttrLabel: Self.peerLabel(deviceId: deviceId),
            kSecReturnRef: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let item,
              CFGetTypeID(item) == SecCertificateGetTypeID()
        else { return nil }
        let certificate = unsafeDowncast(item, to: SecCertificate.self)
        return SecCertificateCopyData(certificate) as Data
    }

    private func savePinnedCertificate(_ certificateData: Data, deviceId: String) throws {
        guard let certificate = SecCertificateCreateWithData(nil, certificateData as CFData) else {
            throw CertificateError.certificateNotUsable
        }
        let add: [CFString: Any] = [
            kSecClass: kSecClassCertificate,
            kSecAttrLabel: Self.peerLabel(deviceId: deviceId),
            kSecValueRef: certificate,
        ]
        SecItemDelete(add as CFDictionary)
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CertificateError.keychainFailure(status: status)
        }
    }
}

/// What can go wrong with a certificate.
public enum CertificateError: LocalizedError {
    /// The certificate could not be made usable.
    case certificateNotUsable
    /// The keychain refused an item.
    case keychainFailure(status: OSStatus)
    /// A paired device showed a different certificate than before.
    case certificateChanged(deviceId: String)

    public var errorDescription: String? {
        switch self {
        case .certificateNotUsable:
            "The certificate could not be created."
        case .keychainFailure(let status):
            "The keychain refused the certificate (status \(status))."
        case .certificateChanged:
            "This device showed a different certificate than before."
        }
    }
}
