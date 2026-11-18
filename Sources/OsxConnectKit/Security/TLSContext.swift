import Foundation
import NIOSSL

/// The TLS setup the link layer uses.
///
/// One context serves both roles. NIOSSL decides whether a connection is a
/// client or a server from the handler that is put in the pipeline, and the
/// peer certificate check is per connection, so each device gets its own
/// pinning rule.
public final class TLSContext: @unchecked Sendable {
    /// The context BoringSSL uses.
    public let nioContext: NIOSSLContext

    /// Builds the context for this Mac's identity.
    public init(identity: CertificateStore.HostIdentity) throws {
        // Our certificate and key. BoringSSL presents them as the server
        // certificate when we are the server, and as the client certificate
        // when the peer asks for one.
        var configuration = TLSConfiguration.makeServerConfiguration(
            certificateChain: [
                .certificate(try KeyMaterial.sslCertificate(identity.certificateData))
            ],
            privateKey: .privateKey(
                try KeyMaterial.sslPrivateKey(identity.privateKeyData)
            )
        )

        // The phone's SSLContext is TLSv1.2, because TLS 1.3 caused trouble
        // on some older devices. Offering more than it accepts would fail the
        // handshake, so the ceiling matches the floor.
        configuration.minimumTLSVersion = .tlsv12
        configuration.maximumTLSVersion = .tlsv12

        // The peer's certificate is self-signed, so the system trust store has
        // nothing useful to say about it. This mode still asks the peer for
        // its certificate and hands the decision to our own check.
        //
        // Plain `.none` would not do. It leaves the verify mode at "none",
        // which means the server never asks for a client certificate and the
        // callback is never called.
        configuration.certificateVerification = .optionalVerification
        configuration.trustRoots = .certificates([])

        nioContext = try NIOSSLContext(configuration: configuration)
    }

    /// The handler for a connection where we are the TLS client.
    ///
    /// That is the case when the phone opened the TCP connection.
    public func clientHandler(
        deviceId: String,
        pinnedCertificate: Data?,
        onRejected: @escaping @Sendable (LinkError) -> Void = { _ in }
    ) throws -> NIOSSLClientHandler {
        try NIOSSLClientHandler(
            context: nioContext,
            serverHostname: nil,
            customVerificationCallback: verificationCallback(
                deviceId: deviceId,
                pinnedCertificate: pinnedCertificate,
                onRejected: onRejected
            )
        )
    }

    /// The handler for a connection where we are the TLS server.
    ///
    /// That is the case when we opened the TCP connection.
    public func serverHandler(
        deviceId: String,
        pinnedCertificate: Data?,
        onRejected: @escaping @Sendable (LinkError) -> Void = { _ in }
    ) -> NIOSSLServerHandler {
        NIOSSLServerHandler(
            context: nioContext,
            customVerificationCallback: verificationCallback(
                deviceId: deviceId,
                pinnedCertificate: pinnedCertificate,
                onRejected: onRejected
            )
        )
    }

    /// The check that decides whether the peer's certificate is the one we
    /// expect.
    ///
    /// The common name must be the device id the peer claimed, and for a
    /// paired device the certificate must be byte for byte the one we pinned
    /// when we paired.
    ///
    /// A rejected certificate fails the handshake. The reason is handed to
    /// `onRejected` first, because the handshake error that follows does not
    /// say which rule was broken.
    private func verificationCallback(
        deviceId: String,
        pinnedCertificate: Data?,
        onRejected: @escaping @Sendable (LinkError) -> Void
    ) -> NIOSSLCustomVerificationCallback {
        { certificates, promise in
            guard let leaf = certificates.first,
                  let peer = KeyMaterial.peerCertificate(leaf)
            else {
                onRejected(.noPeerCertificate)
                promise.fail(LinkError.noPeerCertificate)
                return
            }

            guard CertificatePinning.accepts(
                peer,
                deviceId: deviceId,
                pinned: pinnedCertificate
            ) else {
                onRejected(.certificateRejected)
                promise.fail(LinkError.certificateRejected)
                return
            }

            promise.succeed(.certificateVerified)
        }
    }
}
