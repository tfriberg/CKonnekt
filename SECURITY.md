# Security

## Reporting a problem

Please report a security problem privately rather than in the issue tracker.
Use the private contact listed in the repository's issue tracker, or mail the
maintainer at `github@designpending.com` with the subject line "Security".

Include what you did, what you expected, what happened, and the version of
the app (`About CKonnekt` shows it). If the problem involves a pairing, the
certificates of the two devices are the interesting part: the pairing sheet
shows the verification key and the certificate fingerprint.

You can expect an acknowledgement within a week. If the report turns out to
be a real problem, a fix will be released, and the report will be credited
unless you would rather it stayed anonymous.

## Supported versions

| Version | Supported |
| --- | --- |
| 0.1.x | Yes |

Only the latest release is supported. There is no "long term support" branch
yet.

## How the app is built

The security model follows the KDE Connect clients, so that the same phone
can be used with this app and with the official ones.

- **The link is encrypted.** Every connection starts with a plaintext
  identity packet, as the protocol requires, and the same socket is then
  upgraded to TLS 1.2. The identity packet in the clear carries the device
  id, the name and the protocol version, and nothing else.
- **Certificates are pinned.** When two devices are paired, each one keeps
  the certificate of the other. A later connection that presents a different
  certificate is refused.
- **The common name is checked.** The common name of a certificate has to be
  the device id the other side claimed, so a certificate cannot be lifted
  from one device and used by another.
- **Pairing needs the user.** A pairing request is shown on the Mac and has
  to be approved. The verification key is worked out the same way the KDE
  Connect apps work it out, so the code on the phone and the code on the
  Mac can be compared by hand.
- **Remote input is a separate decision.** Moving the pointer and typing
  need the macOS Accessibility permission, and remote input can be turned
  off for one phone, or for the keyboard on its own.
- **What the phone says it takes is what is sent.** A packet type that the
  phone did not advertise is refused before it goes out, except for the
  identity and pairing packets that the protocol itself needs.
- **The log keeps out the contents.** The debug log names the kind of packet
  that came in and went out. It never records the text of a message, a
  notification, a clipboard entry or a password.

## Known limits

- The name of this Mac and the device id are sent over the local network in
  the clear. That is what the protocol does, and the other KDE Connect apps
  do the same. The name can be changed to one that does not say who owns
  the machine.
- The link is only as safe as the local network. Anyone who can see the
  traffic can see the identity packets. A hostile network can also try to
  pair; pairing still has to be approved on both sides.
- TLS 1.2 is the ceiling, because the phone's TLS stack requires it.
