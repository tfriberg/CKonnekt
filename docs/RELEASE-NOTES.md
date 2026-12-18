# Release notes

The text used on every Forgejo release page. It says what CKonnekt is and
how it compares to KDE Connect, not what changed between versions; the
changelog stays in `CHANGELOG.md`. Replace `<version>` and the signing
sentence for builds that are signed differently.

---

CKonnekt is a native macOS client for KDE Connect, written in SwiftUI. It
talks to the official KDE Connect apps on Android and Linux, and runs on
macOS 26. Everything happens on the local network and on this Mac: no
account, no server, nothing leaves the machine.

**Against KDE Connect**

KDE Connect is a set of plugins, and the phone says in its identity packet
which ones it has. CKonnekt carries the ones below. The rest are named here
too, so nobody waits for a feature that is not there.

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
| Run command | No | The phone asking the Mac to run a command. On the 1.1 list. |
| System volume | No | Reading and changing the Mac's own volume from the phone. On the 1.1 list. |

The digitizer and input-device plugins have no counterpart on a Mac.

Two rows are half done: the phone's media keys steer the Mac, but the Mac
cannot yet steer the phone's music; the phone's alerts come to the Mac, but
the Mac cannot yet send a notification to the phone. Both are on the 1.1
list.

Three things the protocol itself cannot carry, so CKonnekt does not promise
them:

- Answering or declining a call, including a WhatsApp call. There is no
  packet for it.
- Knowing which app a call came from. The telephony packet carries no
  originating-app id and no call id, so a Signal call cannot be told apart
  from an ordinary one.
- The phone's whole call history. The Mac shows the calls it saw while it
  was running.

Android keeps a one-time code out of sight while the phone is locked.
CKonnekt shows what the phone sent, and has a switch that hides codes and
passwords as well.

**Download**

- **CKonnekt-<version>-x86_64.dmg** — macOS 26, Intel (x86_64). Drag
  CKonnekt to Applications.
- Signed with the project's own `CKonnekt` certificate and **not notarised**.
  On another Mac the first launch asks for approval in System Settings →
  Privacy & Security → Open Anyway.
- Source code: the zip and tar.gz archives are under **Assets** below. On
  Apple Silicon, build a native app from source with `./build.sh --arch
  arm64`, or both architectures with `./build.sh --arch universal`.
