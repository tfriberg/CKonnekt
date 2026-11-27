# TLS strategy

Why the link layer uses SwiftNIO and NIOSSL instead of Network.framework.
Done 2026-11-18.

## The constraint

KDE Connect protocol version 8 starts every TCP connection with a plaintext
identity packet and then upgrades **the same socket** to TLS.

The wire order is fixed:

1. Plain TCP connect.
2. Both sides exchange one `kdeconnect.identity` packet in the clear.
3. TLS handshake on the same socket.
4. Both sides exchange a second `kdeconnect.identity` packet inside TLS.

The phone implements step 3 by wrapping the socket it already accepted in an
SSL socket, with automatic closing turned off, and then running the
handshake on that wrapper. The wrapper keeps the same file descriptor
underneath, so the TCP session survives.

[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/security/SslHelper.kt)

The desktop does the same through `QSslSocket.startClientEncryption()` and
`startServerEncryption()`. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)

The iOS client does it with `GCDAsyncSocket.startTLS`. [V](https://github.com/KDE/kdeconnect-ios/blob/master/KDE%20Connect/ObjC%20Network%20Backend/lanBackend/LanLinkProvider.m)

## Who is the TLS client

The side that opens the TCP connection becomes the TLS client.

The phone works this out from how the connection was started: a connection
the phone opened itself makes the phone the TLS client, and a connection the
phone accepted makes the phone the TLS server.

[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt)

So the app must be able to act as both a TLS client and a TLS server. When the
phone is the server it sets `needClientAuth = true` for a trusted device, which
means **we must send a client certificate**. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/security/SslHelper.kt)

## Why Network.framework cannot do it

Network.framework negotiates TLS as part of establishing the connection. The
protocol stack is fixed at that moment.

- The legacy `NWParameters(tls:tcp:)` shape starts the handshake during
  `NWConnection.start`. [V] SDK header
- The macOS 26 `Network.TLS` type is a `StreamProtocol` whose
  `BelowProtocol` is fixed to `TCP`, so a protocol cannot be inserted between
  an application and TLS, and TLS cannot be deferred until after a plaintext
  exchange. [V] `Network.swiftinterface`
- `NWProtocolFramer.Instance.prependApplicationProtocol` only prepends a
  protocol *above* the framer. TLS must sit directly on TCP to run a
  handshake, so this cannot produce a STARTTLS either. [V] SDK header

The practical consequence: a plain `NWConnection` cannot be turned into a TLS
`NWConnection` without losing the TCP session.

## The choice

SwiftNIO with NIOSSL.

- `NIOSSLHandler` can be added to a channel's pipeline after the plaintext
  exchange, which is the standard NIO STARTTLS pattern. The socket is never
  replaced. [V](https://github.com/apple/swift-nio-ssl/blob/main/Sources/NIOSSL/NIOSSLHandler.swift)
- NIOSSL is BoringSSL. It lets us cap the protocol at TLS 1.2, which the
  phone requires, because the phone's `SSLContext` is `TLSv1.2`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/security/SslHelper.kt)
- The client certificate is presented through
  `TLSConfiguration.certificateChain` and `privateKey`. [V](https://github.com/apple/swift-nio-ssl/blob/main/Sources/NIOSSL/TLSConfiguration.swift)
- Peer checking is a per-connection
  `NIOSSLClientHandler.init(context:serverHostname:customVerificationCallback:)`
  and `NIOSSLServerHandler.init(context:customVerificationCallback:)`, which
  receives the peer's certificate so we can pin it. [V](https://github.com/apple/swift-nio-ssl/blob/main/Sources/NIOSSL/NIOSSLClientHandler.swift)

### The verification mode that matters

The custom verification callback is skipped when `certificateVerification` is
`.none`. [V](https://github.com/apple/swift-nio-ssl/blob/main/Sources/NIOSSL/NIOSSLClientHandler.swift)

So the configuration uses `.optionalVerification`, which maps to
`SSL_VERIFY_PEER` without `SSL_VERIFY_FAIL_IF_NO_PEER_CERT`. That gives two
things at once: the server sends a `CertificateRequest`, so the phone offers
its certificate, and our own callback decides whether to accept it. [V](https://github.com/apple/swift-nio-ssl/blob/main/Sources/NIOSSL/SSLContext.swift)

### What the callback checks

1. The certificate's common name equals the device id the peer claimed. This
   is the anti-impersonation check the desktop performs. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
2. For a paired device, the certificate is byte for byte the one pinned at
   pairing time. This is trust on first use, the same rule the phone applies.
   [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/TrustedDevices.kt)

## What stays on Network.framework

- Bonjour browsing, with `NWBrowser`. Browsing does not bind a port, so it
  does not conflict with the NIO listener.
- UDP discovery broadcast, with `NWConnection`.

## What is left out

The mDNS advertisement needs `DNSServiceRegister`, because `NWListener.Service`
has no port parameter on macOS 26 and therefore always advertises the port the
listener itself binds. A small C target wraps `dns_sd.h` so the app can
advertise the port the NIO listener owns without binding it twice.

## Rejected

| Option | Why not |
| --- | --- |
| CocoaAsyncSocket | Proven with the phone, but its last release is from 2020 and it is built on deprecated SecureTransport |
| SecureTransport directly | Deprecated since macOS 10.15, and it means hand-rolling the non-blocking handshake loop |
| Two sockets, one plain and one TLS | The phone upgrades the socket it already accepted, so a second socket is never read |
| TLS from the start | The phone reads the first line as plaintext and fails |
