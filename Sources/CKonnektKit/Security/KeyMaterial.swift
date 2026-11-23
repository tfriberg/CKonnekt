import CryptoKit
import Foundation
import NIOSSL
import Security

/// A peer's certificate, in the form the pinning rules need.
public struct PeerCertificate: Sendable, Equatable {
    /// The certificate in DER form. Two certificates are the same only when
    /// these bytes match.
    public let der: Data
    /// The common name, which the phone sets to its device id.
    public let commonName: String?

    public init(der: Data, commonName: String?) {
        self.der = der
        self.commonName = commonName
    }

    /// Reads a certificate from its DER bytes.
    public init?(der: Data) {
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else { return nil }
        self.der = der
        commonName = SecCertificateCopySubjectSummary(certificate) as String?
    }

    /// The SHA-256 fingerprint, in the colon separated form KDE Connect shows.
    public var fingerprint: String {
        SHA256.hash(data: der)
            .map { String(format: "%02X", $0) }
            .joined(separator: ":")
    }
}

/// The rules that decide whether a peer's certificate is the one we expect.
///
/// Two checks, in this order. The common name must be the device id the peer
/// claimed, which stops one device from claiming to be another. Then, for a
/// paired device, the certificate must be byte for byte the one seen when we
/// paired. That is trust on first use, the same rule the phone applies.
public enum CertificatePinning {
    /// True when the certificate may be trusted for that device id.
    ///
    /// - Parameters:
    ///   - certificate: The certificate the peer presented.
    ///   - deviceId: The device id the peer claimed in its identity packet.
    ///   - pinned: The certificate we pinned for that device, or nil when the
    ///     device is not paired yet.
    public static func accepts(
        _ certificate: PeerCertificate,
        deviceId: String,
        pinned: Data?
    ) -> Bool {
        guard certificate.commonName == deviceId else { return false }
        guard let pinned else { return true }
        return pinned == certificate.der
    }
}

/// The conversions between our own key material and what BoringSSL reads.
public enum KeyMaterial {
    /// The private key in SEC1 form, which is what BoringSSL loads.
    ///
    /// CryptoKit hands out the raw 32 byte secret. SEC1 wraps it with the
    /// curve and the matching public key, which is what an EC private key
    /// looks like on disk.
    ///
    /// The curve and the public key sit inside explicitly tagged fields. That
    /// is what RFC 5915 asks for and what OpenSSL writes, and BoringSSL
    /// rejects the implicit form.
    public static func sec1PrivateKeyDER(_ key: P256.Signing.PrivateKey) -> Data {
        let privateKey = DER.element(tag: DER.octetStringTag, contents: key.rawRepresentation)
        let parameters = DER.context(0, [DER.objectIdentifier(SelfSignedCertificate.namedCurveOID)])
        let publicKey = DER.context(1, [DER.bitString(key.publicKey.x963Representation)])

        return DER.sequence([
            DER.integer(1),
            privateKey,
            parameters,
            publicKey,
        ])
    }

    /// The certificate in the form NIOSSL reads.
    public static func sslCertificate(_ der: Data) throws -> NIOSSLCertificate {
        try NIOSSLCertificate(bytes: Array(der), format: .der)
    }

    /// The private key in the form NIOSSL reads.
    public static func sslPrivateKey(_ der: Data) throws -> NIOSSLPrivateKey {
        try NIOSSLPrivateKey(bytes: Array(der), format: .der)
    }

    /// The peer certificate as our pinning rules want it.
    public static func peerCertificate(_ certificate: NIOSSLCertificate) -> PeerCertificate? {
        guard let der = try? certificate.toDERBytes() else { return nil }
        return PeerCertificate(der: Data(der))
    }
}
