import CryptoKit
import Foundation
import OsxConnectKit

// Writes a certificate to /tmp for inspection with openssl.
let key = P256.Signing.PrivateKey()
let identity = SelfSignedCertificate.make(
    commonName: "abcdef0123456789abcdef0123456789",
    privateKey: key
)
try identity.certificateData.write(to: URL(fileURLWithPath: "/tmp/osxconnect-cert.der"))
FileHandle.standardError.write(Data("wrote /tmp/osxconnect-cert.der\n".utf8))
