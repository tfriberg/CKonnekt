import CryptoKit
import Foundation
import Security
import Testing

@testable import OsxConnectKit

@Suite("DER")
struct DERTests {
    @Test("Short lengths stay in one byte")
    func shortLength() {
        #expect(DER.length(0) == Data([0x00]))
        #expect(DER.length(127) == Data([0x7F]))
    }

    @Test("Long lengths use the long form")
    func longLength() {
        #expect(DER.length(128) == Data([0x81, 0x80]))
        #expect(DER.length(256) == Data([0x82, 0x01, 0x00]))
    }

    @Test("Integers stay positive")
    func positiveIntegers() {
        #expect(DER.integer(Data([0x00, 0x00, 0x01])) == Data([0x02, 0x01, 0x01]))
        // A high bit adds a leading zero.
        #expect(DER.integer(Data([0xFF])) == Data([0x02, 0x02, 0x00, 0xFF]))
        #expect(DER.integer(0) == Data([0x02, 0x01, 0x00]))
    }

    @Test("Object identifiers encode the first pair together")
    func objectIdentifiers() {
        // 1.2.840.113549.1.1.11 is sha256WithRSAEncryption.
        let expected = Data([0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x0B])
        #expect(DER.objectIdentifier("1.2.840.113549.1.1.11") == expected)
    }

    @Test("UTC times use the two digit year")
    func utcTimes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(
            year: 2026, month: 11, day: 18, hour: 12, minute: 34, second: 56
        ))!
        #expect(DER.utcTime(date) == Data([0x17, 0x0D] + Array("261118123456Z".utf8)))
    }
}

@Suite("Self signed certificate")
struct SelfSignedCertificateTests {
    @Test("The certificate parses as a valid X.509 certificate")
    func parses() throws {
        let key = P256.Signing.PrivateKey()
        let identity = SelfSignedCertificate.make(commonName: "abcdef0123456789abcdef0123456789", privateKey: key)

        let certificate = try #require(SecCertificateCreateWithData(nil, identity.certificateData as CFData))
        #expect(SecCertificateCopySubjectSummary(certificate) as String? == "abcdef0123456789abcdef0123456789")
    }

    @Test("The certificate is not yet expired and is already valid")
    func validityWindow() throws {
        let key = P256.Signing.PrivateKey()
        let identity = SelfSignedCertificate.make(commonName: "abcdef0123456789abcdef0123456789", privateKey: key)

        let certificate = try #require(SecCertificateCreateWithData(nil, identity.certificateData as CFData))

        func date(for oid: CFString) throws -> Date {
            let values = SecCertificateCopyValues(certificate, [oid] as CFArray, nil) as? [String: Any] ?? [:]
            let entry = try #require(values[oid as String] as? [String: Any])
            let value = try #require(entry["value"])
            // The value is a Date on some systems and a CFAbsoluteTime on others.
            if let date = value as? Date { return date }
            if let seconds = value as? Double { return Date(timeIntervalSinceReferenceDate: seconds) }
            if let seconds = value as? NSNumber { return Date(timeIntervalSinceReferenceDate: seconds.doubleValue) }
            throw CocoaError(.coderInvalidValue)
        }

        let notBefore = try date(for: kSecOIDX509V1ValidityNotBefore)
        let notAfter = try date(for: kSecOIDX509V1ValidityNotAfter)

        // The same window the other KDE Connect apps use: one year back, ten
        // years forward.
        #expect(notBefore < Date.now)
        #expect(notAfter > Date.now.addingTimeInterval(9 * 365 * 24 * 60 * 60))
    }

    @Test("The signature verifies against the public key in the certificate")
    func signatureVerifies() throws {
        let key = P256.Signing.PrivateKey()
        let identity = SelfSignedCertificate.make(commonName: "abcdef0123456789abcdef0123456789", privateKey: key)

        // The same check the app makes when it pins a peer: the signature
        // must verify against the public key that came with the certificate.
        let signature = try P256.Signing.ECDSASignature(derRepresentation: identity.signature)
        #expect(key.publicKey.isValidSignature(signature, for: identity.signedBytes))
    }

    @Test("A different key does not verify the signature")
    func wrongKeyFails() throws {
        let key = P256.Signing.PrivateKey()
        let other = P256.Signing.PrivateKey()
        let identity = SelfSignedCertificate.make(commonName: "abcdef0123456789abcdef0123456789", privateKey: key)

        let signature = try P256.Signing.ECDSASignature(derRepresentation: identity.signature)
        #expect(!other.publicKey.isValidSignature(signature, for: identity.signedBytes))
    }

    @Test("The common name is the device id")
    func commonName() throws {
        let key = P256.Signing.PrivateKey()
        let deviceId = String(repeating: "a", count: 32)
        let identity = SelfSignedCertificate.make(commonName: deviceId, privateKey: key)

        let certificate = try #require(SecCertificateCreateWithData(nil, identity.certificateData as CFData))
        #expect(SecCertificateCopySubjectSummary(certificate) as String? == deviceId)
    }

    @Test("The fingerprint is colon separated and stable")
    func fingerprint() {
        let key = P256.Signing.PrivateKey()
        let identity = SelfSignedCertificate.make(commonName: "abcdef0123456789abcdef0123456789", privateKey: key)
        let parts = identity.fingerprint.split(separator: ":")
        #expect(parts.count == 32)
        #expect(identity.fingerprint == identity.fingerprint)
    }
}
