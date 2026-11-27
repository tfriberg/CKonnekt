import CryptoKit
import Foundation

/// Builds the self-signed X.509 certificate that identifies this Mac.
///
/// The phone pins the certificate it sees during pairing and refuses to
/// connect to a device that later presents a different one. The common name
/// must be the device id, because the phone checks that the name in the
/// identity packet matches the certificate.
public struct SelfSignedCertificate {
    /// The object identifier for ecdsa-with-SHA256.
    static let signatureAlgorithmOID = "1.2.840.10045.4.3.2"
    /// The object identifier for prime256v1, also called secp256r1.
    static let namedCurveOID = "1.2.840.10045.3.1.7"
    /// The object identifier for id-ecPublicKey.
    static let publicKeyAlgorithmOID = "1.2.840.10045.2.1"
    /// The object identifier for a common name.
    static let commonNameOID = "2.5.4.3"
    /// The object identifier for an organization.
    static let organizationOID = "2.5.4.10"
    /// The object identifier for an organizational unit.
    static let organizationalUnitOID = "2.5.4.11"

    /// The private key and the matching certificate.
    public struct Identity: Sendable {
        /// The private key.
        public let privateKey: P256.Signing.PrivateKey
        /// The certificate in DER form.
        public let certificateData: Data
        /// The common name, which is the device id.
        public let commonName: String
        /// The bytes that were signed, for checking the signature later.
        public let signedBytes: Data
        /// The signature over those bytes.
        public let signature: Data

        public init(
            privateKey: P256.Signing.PrivateKey,
            certificateData: Data,
            commonName: String,
            signedBytes: Data,
            signature: Data
        ) {
            self.privateKey = privateKey
            self.certificateData = certificateData
            self.commonName = commonName
            self.signedBytes = signedBytes
            self.signature = signature
        }

        /// The SHA-256 fingerprint of the certificate, in the colon separated
        /// form the KDE Connect apps show.
        public var fingerprint: String {
            let digest = SHA256.hash(data: certificateData)
            return digest.map { String(format: "%02X", $0) }.joined(separator: ":")
        }
    }

    /// Builds a certificate for one device.
    ///
    /// The certificate is valid from one year ago until ten years from now,
    /// which is the same window the other KDE Connect apps use.
    public static func make(
        commonName: String,
        privateKey: P256.Signing.PrivateKey,
        now: Date = .now
    ) -> Identity {
        let serialNumber = Int.random(in: 1...Int(Int32.max))
        let notBefore = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now
        let notAfter = Calendar.current.date(byAdding: .year, value: 10, to: now) ?? now

        let name = distinguishedName(commonName: commonName)
        let subjectPublicKeyInfo = subjectPublicKeyInfo(for: privateKey.publicKey)

        let tbs = DER.sequence([
            // version, v3
            DER.context(0, [DER.integer(2)]),
            DER.integer(serialNumber),
            DER.sequence([DER.objectIdentifier(signatureAlgorithmOID)]),
            name,
            DER.sequence([DER.utcTime(notBefore), DER.utcTime(notAfter)]),
            name,
            subjectPublicKeyInfo,
        ])

        let signature = try! privateKey.signature(for: DER.tbsCertificateBytes(tbs))
        let certificate = DER.sequence([
            tbs,
            DER.sequence([DER.objectIdentifier(signatureAlgorithmOID)]),
            DER.bitString(signature.derRepresentation),
        ])

        return Identity(
            privateKey: privateKey,
            certificateData: certificate,
            commonName: commonName,
            signedBytes: tbs,
            signature: signature.derRepresentation
        )
    }

    /// The distinguished name: common name, organization, organizational unit.
    ///
    /// The order matches what the other KDE Connect apps write, so a person
    /// comparing certificates sees the same layout.
    ///
    /// The organization and the unit say that this certificate belongs to
    /// CKonnekt. The other KDE Connect apps write "KDE" and "KDE Connect"
    /// there, but no peer reads those two fields: the only field that
    /// matters is the common name, which has to be the device id. A
    /// certificate that claims to be issued by KDE would be a false claim,
    /// so this app does not make it.
    private static func distinguishedName(commonName: String) -> Data {
        let commonName = DER.set([
            DER.sequence([
                DER.objectIdentifier(commonNameOID),
                DER.utf8String(commonName),
            ])
        ])
        let organization = DER.set([
            DER.sequence([
                DER.objectIdentifier(organizationOID),
                DER.utf8String("CKonnekt"),
            ])
        ])
        let organizationalUnit = DER.set([
            DER.sequence([
                DER.objectIdentifier(organizationalUnitOID),
                DER.utf8String("CKonnekt"),
            ])
        ])
        return DER.sequence([commonName, organization, organizationalUnit])
    }

    /// The public key in the form X.509 wants.
    private static func subjectPublicKeyInfo(for key: P256.Signing.PublicKey) -> Data {
        let algorithm = DER.sequence([
            DER.objectIdentifier(publicKeyAlgorithmOID),
            DER.objectIdentifier(namedCurveOID),
        ])
        let point = key.x963Representation
        return DER.sequence([algorithm, DER.bitString(point)])
    }
}

extension DER {
    /// The bytes that get signed.
    ///
    /// CryptoKit signs the encoded structure, and the encoding is already
    /// final, so this returns the bytes unchanged. It exists so the signing
    /// step reads the same in every place.
    static func tbsCertificateBytes(_ tbs: Data) -> Data {
        tbs
    }
}
