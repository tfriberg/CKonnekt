# Third-party notices

CKonnekt itself is under the GNU General Public License, version 3 or later
(`LICENSE`). The components below are not part of this repository; they are
fetched by SwiftPM and linked into the app. Their licence texts are shipped
inside the app bundle, under `Contents/Resources/Licenses`.

## SwiftNIO

- Project: <https://github.com/apple/swift-nio>
- Version: 2.105.0
- Licence: Apache License 2.0 (`Resources/Licenses/Apache-2.0.txt`)

Copyright the SwiftNIO project authors.

CKonnekt uses NIOCore, NIOConcurrencyHelpers, NIOPosix and NIOTLS. The link
layer needs a socket stack that can upgrade a TCP connection to TLS in
place, which is what the KDE Connect protocol requires.

## NIOSSL

- Project: <https://github.com/apple/swift-nio-ssl>
- Version: 2.37.6
- Licence: Apache License 2.0 (`Resources/Licenses/Apache-2.0.txt`)

Copyright the SwiftNIO project authors.

## BoringSSL

NIOSSL is a wrapper around BoringSSL, which is linked in through it.

- Project: <https://boringssl.googlesource.com/boringssl/>
- Revision: 8eb25be6fa18d475291122887a7bccd3762ff236
- Licence: Apache License 2.0, plus the OpenSSL and SSLeay licences
  (`Resources/Licenses/BoringSSL-LICENSE.txt`)

The licence file shipped here is the one from that revision. It carries the
Apache 2.0 terms and the OpenSSL and SSLeay terms, which apply to the parts
of BoringSSL that come from OpenSSL.

## swift-atomics, swift-collections, swift-system

- Versions: 1.3.1, 1.7.6, 1.9.0
- Licence: Apache License 2.0 (`Resources/Licenses/Apache-2.0.txt`)

Copyright the Swift project authors.

These are dependencies of SwiftNIO.

## The KDE Connect protocol

The protocol CKonnekt speaks is the work of the KDE community. The reference
clients are GPL-3.0 licensed:

- kdeconnect-android, <https://github.com/KDE/kdeconnect-android>
- kdeconnect-kde, <https://github.com/KDE/kdeconnect-kde>

CKonnekt is an independent implementation. No code from those projects is
copied into this repository; the protocol was implemented from its
published shape and behaviour. The names of the packet types are the
protocol's own, and they are used so that the clients can talk to each
other.

KDE Connect is a trademark of the KDE community. CKonnekt is not affiliated
with, endorsed by, or sponsored by KDE e.V.
