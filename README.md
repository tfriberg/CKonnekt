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

## The menu bar icon

CKonnekt lives in the menu bar. The icon opens the menu with the commands
that act on each device, and it takes a file drop. A drop carries files, not
folders: a folder is refused with a sentence that says so.

macOS decides where the icon sits, and it remembers the place you put it. If
the icon is not where you want it, drag it with the Command key held down.
macOS keeps it there after a restart.

A utility that hides menu bar icons, such as Hidden Bar, puts new icons in
the hidden part of the menu bar, which can be off the edge of the screen. Drag
the icon out of it the same way, and macOS keeps it in sight.

## Against KDE Connect

KDE Connect is a set of plugins, and the phone says in its identity packet
which of them it has. CKonnekt carries the ones below. The rest are named
here too, so nobody waits for a feature that is not there.

| The phone's plugin | In CKonnekt | What it does here |
| --- | --- | --- |
| Battery | Yes | The phone's battery level, and whether it is charging |
| Calls | Yes | The calls the phone reports, and the Mac can mute its ringer |
| Clipboard | Yes | Copy on one side, paste on the other |
| Contacts | Yes | The phone's contacts, with their photos |
| Files (Share) | Yes | Send a file to the phone, or receive one from it |
| Find my phone | Yes | Make the phone ring, and find it with the phone's own Found it banner |
| Media keys | Yes | The phone's media keys play and pause the Mac |
| Notifications | Yes | The phone's alerts in Notification Center, with a reply and the phone's own actions |
| Ping | Yes | The phone's Send ping shows up here, and the Mac can ping the phone from the menus |
| Presenter | Yes | The presenter buttons |
| Remote input | Yes | The phone drives the pointer and the keyboard of the Mac |
| SMS | Yes | Read the phone's texts and write new ones |
| SFTP | Yes | Browse the folders on the phone |
| Connectivity report | No | The phone's own way of saying that it has internet |
| Run command | No | The phone asking the Mac to run a command. It is on the 1.1 list. |
| System volume | No | Reading and changing the Mac's own volume from the phone. It is on the 1.1 list. |

The phone's remaining plugins, the digitizer and the input devices, have no
counterpart on a Mac.

Two of the rows are half done. The phone's media keys steer the Mac, but the
Mac cannot yet steer the phone's music, and the phone's alerts come to the
Mac, but the Mac cannot yet send a notification to the phone. Both are on the
1.1 list.

Three things the protocol itself cannot carry, so CKonnekt does not promise
them:

- Answering or declining a call, including a WhatsApp call. There is no
  packet for it.
- Knowing which app a call came from. The telephony packet carries no
  originating-app id and no call id, so a Signal call cannot be told apart
  from an ordinary one.
- The phone's whole call history. The Mac shows the calls it saw while it
  was running.

The phone decides what it hides: Android keeps a one-time code out of sight
while the phone is locked. CKonnekt shows what the phone sent, and has a
switch that hides codes and passwords as well.

## Requirements

- macOS 26 or later.
- Xcode 26 (or a Swift 6.2 toolchain) for building.
- A phone with KDE Connect, on the same local network.

## Build and install

```sh
./build.sh                    # release build for this Mac, installs to ~/Applications/CKonnekt.app
./build.sh --debug            # debug build
./build.sh --open             # install, then quit the running copy and open the new one
./build.sh --arch universal   # Intel and Apple Silicon in one app
```

`build.sh` compiles the package, builds the icon, signs the app with your
Developer ID, CKonnekt or Apple Development certificate when one is
available (and ad hoc otherwise), and installs it.

By default the app is built for the Mac that runs the script. `--arch arm64`
or `--arch x86_64` cross-builds for one architecture, and `--arch universal`
builds both into a single app that runs natively on Apple Silicon and Intel
Macs.

### Signing

macOS delivers the phone's alerts to Notification Center only for an app that
carries a real signature. An ad-hoc build runs fine, but its alerts stay
inside the app.

**1.0 ships signed with the `CKonnekt` certificate and is not notarised.**
Notarisation needs a paid Apple Developer Program membership, which this
project does not have. On another Mac the first launch therefore asks the
person to approve the app by hand: System Settings → Privacy & Security →
**Open Anyway**. Nothing about the app changes after that; only the first
launch does. When a Developer ID certificate exists, `build.sh` picks it up
on its own and the app can be notarised without a code change.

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

#### A certificate of your own

If the Mac has no certificate at all, CKonnekt can make one for you:

```sh
tools/make-self-signed-cert.sh
```

That writes a ten-year self-signed code signing identity named `CKonnekt`
into your login keychain and trusts it for code signing on this Mac. The
private key never leaves the keychain, and the certificate is not published
and not part of this repository: a certificate trusted on one Mac says
nothing about another, so everyone who wants to sign CKonnekt runs the
script on their own Mac.

It takes a few seconds, and it is enough for the alerts to reach
Notification Center on your own Mac. It is not enough for a build you hand
to somebody else: a self-signed certificate is unknown to their Mac, so
Gatekeeper asks them to approve the app by hand.

To see what the Mac has, or to take the identity away again:

```sh
tools/make-self-signed-cert.sh --check
tools/make-self-signed-cert.sh --remove
```

#### Which identity is used

`build.sh` picks the identity for you: Developer ID Application first, then
the self-signed `CKonnekt` certificate, then Apple Development, then ad hoc.
To name one yourself:

```sh
./build.sh --sign "Developer ID Application: Your Name (TEAMID)"
./build.sh --sign "CKonnekt"
CKONNEKT_SIGN_IDENTITY="Your Name (TEAMID)" ./build.sh
```

To see what a Mac has:

```sh
security find-identity -v -p codesigning
```

Settings → Build says which kind of signature the running app carries.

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

### The session check

```sh
~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt --session-check
```

The app runs the way it always does, and every two seconds it writes down
what it can see about itself and the phone: the kind of signature the build
carries, what macOS allows the app to show, where the menu bar icon sits,
which phones are connected, and for every text the Mac sent, how many times
it went on the wire and how many copies the phone holds.

The report is at
`~/Library/Application Support/CKonnekt/Session/session-check.json`, in the
app's own private folder. It is a machine-readable summary of facts and
rules, and it holds no message text: a text is named by a fingerprint of its
words, so the report can be pasted into a bug report without carrying the
words with it.

The rules are the ones that matter most: a text that was on the wire is never
queued, the app never puts a text on the wire twice without the user asking,
and the phone never holds more copies of a text than the Mac sent.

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
