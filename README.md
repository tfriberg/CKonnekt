# CKonnekt

A native macOS client for [KDE Connect](https://kdeconnect.kde.org/),
written in SwiftUI. It talks to the official KDE Connect apps on Android and
Linux, and looks like a Mac app rather than a port.

Everything happens on the local network and on this Mac. There is no
account, no server, and nothing leaves the machine.

## What it does

- **Pairing.** Find the phone over Bonjour and UDP, pair it, and compare the
  verification key the phone shows with the one on the Mac.
- **Messages.** Read and send the phone's text messages, with the contacts
  the phone knows.
- **Calls.** See the call history, and ring the phone.
- **Notifications.** Mirror the phone's notifications, with their apps and
  their icons, and decide which apps may interrupt.
- **Clipboard.** Copy on one device, paste on the other.
- **Files.** Send files to the phone and browse the phone's storage.
- **Remote control.** Move the pointer, scroll, click, use the presenter
  buttons, the media keys, and the keyboard from the phone.
- **Device state.** Battery level, connection state, and the phone's name.

## Requirements

- macOS 26 or later.
- Xcode 26 (or a Swift 6.2 toolchain) for building.
- A phone with KDE Connect, on the same local network.

## Build and install

```sh
./build.sh            # release build, installs to ~/Applications/CKonnekt.app
./build.sh --debug    # debug build
./build.sh --open     # install, then quit the running copy and open the new one
```

`build.sh` compiles the package, builds the icon, signs the app with your
Developer ID or Apple Development certificate when one is available (and ad
hoc otherwise), and installs it.

### Signing

macOS delivers the phone's alerts to Notification Center only for an app that
carries a real signature. An ad-hoc build runs fine, but its alerts stay
inside the app.

Signing needs two things:

1. **A certificate with its private key** in your login keychain. Xcode
   makes one: **Settings → Accounts → Manage Certificates → + → Apple
   Development**. That one is free and is enough for your own Mac.
   **Developer ID Application** needs a paid Apple Developer Program
   membership, and it is the one to use for a build you hand to other
   people.
2. **The Apple intermediate certificate** that issued it. macOS builds no
   signing chain without that intermediate, and a Mac that has not signed
   anything for a while often carries only the retired ones. When it is
   missing, `security find-identity` comes up empty and `codesign` says
   `unable to build chain to self-signed root`.

`tools/setup-signing.sh` installs the intermediates that are missing and
tells you what is left to do:

```sh
tools/setup-signing.sh
```

`build.sh` then picks the identity for you: Developer ID Application first,
then Apple Development, then ad hoc. To name one yourself:

```sh
./build.sh --sign "Developer ID Application: Your Name (TEAMID)"
CKONNEKT_SIGN_IDENTITY="Your Name (TEAMID)" ./build.sh
```

To see what a Mac has:

```sh
security find-identity -v -p codesigning
```

A build you share with other people needs a Developer ID signature **and**
notarisation, or Gatekeeper will ask the person to approve it by hand.

## Run the checks

```sh
swift test            # the unit tests
tools/selftest.sh     # the app's own functions, on a throwaway store
tools/snap.sh         # a screenshot of every page, light and dark
tools/grid-lint.sh    # the layout grid
```

The self-test, the snapshots and the seed data all refuse to run against the
real database. Point `APP_STORE` at a file in a temporary folder when you
want to try them.

## Privacy

- The database, the credentials, the notification icons and the debug log
  are stored under `~/Library/Application Support/CKonnekt/` and are
  readable only by the user: `0700` for the folders, `0600` for the files.
- The debug log is written by debug builds only. It records the kind of
  packet that came in and went out, never the contents, and it is capped in
  size.
- The name this Mac shows on the phone travels over the network in the
  clear, as it does in KDE Connect. The name of the Mac is used as the
  starting point, and it can be changed in Settings.
- Nothing is sent anywhere except to the phone on the local network.

## Security

The link to the phone is TLS, with the certificate of the phone pinned when
the two devices are paired, the way the KDE Connect apps do it. The pairing
key is a help for the user, not a lock.

Remote control needs the macOS Accessibility permission, and it can be
turned off per phone and for the keyboard on its own.

Report a problem in `SECURITY.md`.

## Credits

CKonnekt is an independent implementation of the KDE Connect protocol. The
protocol, and the reference clients it talks to, are the work of the KDE
community.

## Licence

The code is under the GNU General Public License, version 3 or later. See
`LICENSE`.

The artwork is under CC BY-SA 4.0. See `NOTICE`.

The bundled third-party components are under the Apache License 2.0. See
`THIRD_PARTY_NOTICES.md`.
