import CryptoKit
import Foundation

/// The short code two devices show while they pair.
///
/// The phone shows a code of eight letters and digits while it waits for
/// the user to approve a pairing, and the desktop shows the same code. The
/// user can then see that both screens carry the same code, which says that
/// the two devices are talking to each other and not to someone in between.
///
/// The code is built the way the KDE Connect apps build it, so the number
/// on the phone and the number on the Mac are the same:
///
/// - the public key of each certificate is taken on its own,
/// - the two are put in one order that does not depend on who asks, the
///   larger one first,
/// - the pairing timestamp is added as text when the protocol is version 8,
/// - the bytes are hashed with SHA-256,
/// - the first eight letters of the hash are shown, in capitals.
///
/// The code is a help for the user, not a lock. It is 32 bits, and the lock
/// is the certificate that the two devices pin when they pair.
public enum PairingVerificationKey {
    /// The code for one pairing, or nil when it cannot be worked out.
    ///
    /// - Parameters:
    ///   - ownCertificate: This Mac's certificate, in DER form.
    ///   - peerCertificate: The other device's certificate, in DER form.
    ///   - timestamp: The timestamp of the pairing request, in seconds since
    ///     the epoch. The phone puts one in every request it sends.
    ///   - protocolVersion: The protocol version the two devices speak.
    public static func make(
        ownCertificate: Data,
        peerCertificate: Data,
        timestamp: Int?,
        protocolVersion: Int
    ) -> String? {
        guard let ownKey = SubjectPublicKeyInfo.extract(from: ownCertificate),
              let peerKey = SubjectPublicKeyInfo.extract(from: peerCertificate)
        else { return nil }

        // The larger key goes first. Both sides do the same, so the order
        // does not depend on who asked to pair.
        let bytes = ownKey.lexicographicallyPrecedes(peerKey)
            ? peerKey + ownKey
            : ownKey + peerKey

        var hashed = bytes
        if protocolVersion >= 8, let timestamp {
            hashed.append(contentsOf: Array(String(timestamp).utf8))
        }

        let digest = SHA256.hash(data: hashed)
        return digest
            .map { String(format: "%02X", $0) }
            .joined()
            .prefix(8)
            .description
    }
}

/// The public key of a certificate, in the form the verification key needs.
///
/// The key is taken from the certificate as it stands, so it is the same
/// bytes on both sides of a pairing, whatever kind of key the certificate
/// holds.
public enum SubjectPublicKeyInfo {
    /// The public key of a certificate, in DER form.
    ///
    /// The certificate is a sequence, and the signed part of it holds the
    /// public key as a sequence of an algorithm and a bit string. That pair
    /// is what the key looks like on its own, and it is what the two sides
    /// hash.
    ///
    /// - Returns: The public key in DER form, or nil when the certificate
    ///   does not hold one.
    public static func extract(from certificate: Data) -> Data? {
        var outerReader = Reader(certificate)
        guard let outer = outerReader.element() else { return nil }
        var signedReader = Reader(outer.contents)
        guard let signed = signedReader.element() else { return nil }
        var signedParts = Reader(signed.contents)
        let key = signedParts.elements().first(where: { element in
            guard element.tag == DER.sequenceTag else { return false }
            var partsReader = Reader(element.contents)
            let parts = partsReader.elements()
            guard parts.count == 2 else { return false }
            return parts[0].tag == DER.sequenceTag && parts[1].tag == DER.bitStringTag
        })
        return key?.encoded
    }

    /// One part of a DER encoding.
    struct Element {
        /// The tag byte.
        let tag: UInt8
        /// The bytes the tag and the length stand for.
        let contents: Data
        /// The whole element, tag and length and contents.
        let encoded: Data
    }

    /// A reader that walks through a DER encoding.
    struct Reader {
        private let bytes: Data
        private var offset: Int

        init(_ bytes: Data) {
            self.bytes = bytes
            self.offset = 0
        }

        /// The next element, or nil when the bytes are not DER.
        mutating func element() -> Element? {
            guard offset < bytes.count else { return nil }
            let start = offset
            let tag = bytes[offset]
            offset += 1
            guard offset < bytes.count else { return nil }
            let first = bytes[offset]
            offset += 1

            var length = 0
            if first & 0x80 == 0 {
                length = Int(first)
            } else {
                let count = Int(first & 0x7F)
                guard count > 0, count <= 4, offset + count <= bytes.count else { return nil }
                for _ in 0..<count {
                    length = (length << 8) | Int(bytes[offset])
                    offset += 1
                }
            }
            guard offset + length <= bytes.count else { return nil }
            let contents = bytes.subdata(in: offset..<(offset + length))
            let end = offset + length
            let encoded = bytes.subdata(in: start..<end)
            offset = end
            return Element(tag: tag, contents: contents, encoded: encoded)
        }

        /// Every element in a constructed value.
        mutating func elements() -> [Element] {
            var found: [Element] = []
            while let element = element() {
                found.append(element)
            }
            return found
        }
    }
}
