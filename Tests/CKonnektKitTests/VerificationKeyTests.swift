import CryptoKit
import Foundation
import Testing

@testable import CKonnektKit

@Suite("The pairing verification key")
struct PairingVerificationKeyTests {
    /// A certificate with a key of its own, so the tests do not depend on a
    /// phone.
    private func certificate() -> Data {
        SelfSignedCertificate.make(
            commonName: DeviceId.generate(),
            privateKey: P256.Signing.PrivateKey()
        ).certificateData
    }

    /// The same thing the KDE Connect apps do, written out again, so the
    /// test says what the rule is rather than what the code happens to do.
    private func referenceKey(
        own: Data,
        peer: Data,
        timestamp: Int?,
        protocolVersion: Int
    ) -> String? {
        guard let ownKey = SubjectPublicKeyInfo.extract(from: own),
              let peerKey = SubjectPublicKeyInfo.extract(from: peer)
        else { return nil }

        var bytes: Data
        if ownKey.lexicographicallyPrecedes(peerKey) {
            bytes = peerKey + ownKey
        } else {
            bytes = ownKey + peerKey
        }
        if protocolVersion >= 8, let timestamp {
            bytes.append(contentsOf: Array(String(timestamp).utf8))
        }
        let digest = SHA256.hash(data: bytes)
        return digest
            .map { String(format: "%02X", $0) }
            .joined()
            .prefix(8)
            .description
    }

    @Test("The key is eight letters and digits")
    func shape() throws {
        let key = try #require(PairingVerificationKey.make(
            ownCertificate: certificate(),
            peerCertificate: certificate(),
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
        #expect(key.count == 8)
        #expect(key.allSatisfy { $0.isHexDigit })
        #expect(key == key.uppercased())
    }

    @Test("Both devices reach the same key")
    func sameOnBothSides() throws {
        let own = certificate()
        let peer = certificate()
        let mine = try #require(PairingVerificationKey.make(
            ownCertificate: own,
            peerCertificate: peer,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
        let theirs = try #require(PairingVerificationKey.make(
            ownCertificate: peer,
            peerCertificate: own,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
        #expect(mine == theirs)
    }

    @Test("The key is the one the KDE Connect apps work out")
    func matchesTheRule() throws {
        let own = certificate()
        let peer = certificate()
        let key = try #require(PairingVerificationKey.make(
            ownCertificate: own,
            peerCertificate: peer,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
        #expect(key == referenceKey(
            own: own,
            peer: peer,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
    }

    @Test("The timestamp counts in version 8 and not in version 7")
    func timestampFollowsTheProtocol() throws {
        let own = certificate()
        let peer = certificate()
        let eight = try #require(PairingVerificationKey.make(
            ownCertificate: own,
            peerCertificate: peer,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
        let seven = try #require(PairingVerificationKey.make(
            ownCertificate: own,
            peerCertificate: peer,
            timestamp: 1_763_000_000,
            protocolVersion: 7
        ))
        #expect(eight != seven)
        #expect(seven == referenceKey(
            own: own,
            peer: peer,
            timestamp: nil,
            protocolVersion: 7
        ))
    }

    @Test("A different request gives a different key")
    func differentRequestsGiveDifferentKeys() throws {
        let own = certificate()
        let peer = certificate()
        let first = try #require(PairingVerificationKey.make(
            ownCertificate: own,
            peerCertificate: peer,
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ))
        let second = try #require(PairingVerificationKey.make(
            ownCertificate: own,
            peerCertificate: peer,
            timestamp: 1_763_000_001,
            protocolVersion: 8
        ))
        #expect(first != second)
    }

    @Test("Bytes that are not a certificate give no key")
    func rubbishGivesNoKey() {
        #expect(PairingVerificationKey.make(
            ownCertificate: Data([0x00, 0x01, 0x02]),
            peerCertificate: certificate(),
            timestamp: 1_763_000_000,
            protocolVersion: 8
        ) == nil)
    }
}

@Suite("The public key of a certificate")
struct SubjectPublicKeyInfoTests {
    @Test("The key is found in a certificate")
    func findsTheKey() throws {
        let identity = SelfSignedCertificate.make(
            commonName: DeviceId.generate(),
            privateKey: P256.Signing.PrivateKey()
        )
        let key = try #require(SubjectPublicKeyInfo.extract(from: identity.certificateData))
        // The key of an EC certificate is a sequence of an algorithm and a
        // bit string.
        #expect(key.first == DER.sequenceTag)
        #expect(key.count > 32)
    }

    @Test("The same certificate always gives the same key")
    func stable() {
        let identity = SelfSignedCertificate.make(
            commonName: DeviceId.generate(),
            privateKey: P256.Signing.PrivateKey()
        )
        let first = SubjectPublicKeyInfo.extract(from: identity.certificateData)
        let second = SubjectPublicKeyInfo.extract(from: identity.certificateData)
        #expect(first == second)
    }
}
