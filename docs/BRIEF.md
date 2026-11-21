# OsxConnect

A native macOS client for KDE Connect that gives an Android phone the same
integration a Mac gets from an iPhone, without a second paid app.

## Replaces

`/Applications/KDE Connect.app`, the Qt build that lives in the menu bar with
no window and shows Plasma-style dialogs. OsxConnect keeps the KDE Connect
protocol so the phone app on the user's GrapheneOS device stays exactly as it
is, and replaces only the Mac side.

## Main jobs

1. **See the phone.** A dashboard that answers whether the phone is connected,
   how much battery it has, and what is syncing right now.
2. **Read and reply from the Mac.** SMS threads and mirrored notifications in
   native Mac layouts, with inline reply.
3. **Move things without picking up the phone.** File transfer, clipboard sync
   in both directions, and a menu bar target where a dragged file goes
   straight to the phone.

## Data

- **Device**: id, name, type, protocol version, reachable, battery percent,
  charging, last seen
- **Thread**: id, address, contact name, messages, unread count
- **Message**: id, thread id, body, date, direction, read state, subscription id
- **MessageAttachment**: part id, kind, filename, preview, full file
- **Notification**: id, app name, title, text, timestamp, actions, reply id
- **ClipboardEntry**: content, kind (text or image), timestamp, source
- **Transfer**: id, direction, filename, bytes sent and received, state

## Shape

Sidebar window plus a menu bar item, macOS 26 or later. Local data only.
Works offline on the local network. No accounts, no cloud, no server.

## System hooks

Menu bar item with a drag-and-drop file target and a "Send Clipboard to Phone"
action. Local Network permission. Notification permission. Finder Services
("Send to phone") in a later milestone. URL scheme `osxconnect` in a later
milestone.

## Reference

Bounce Connect (`bounceconnect.app`) for look and feel. KDE Connect for
behavior and protocol.

## Look

Native macOS with the system accent color. Materials, sidebar, toolbar, and
sheet treatments follow the platform, not a brand. Two screens borrow their
structure from Bounce: the dashboard status card and the iMessage-style SMS
bubble thread. Everything else is built to macOS conventions from the
`mac-design` skill.

## Not in version one

- Answering or declining calls. No KDE Connect packet type exists for it, and
  the stock phone app cannot be taught to do so without a fork. Version one
  shows ring and missed-call alerts instead.
- Transfer resume. The protocol carries no resume token.
- Remote file browser over SFTP.
- Call audio routing.
- Wallpaper sync and phone telemetry beyond battery.
- Chrome or Safari extension.

## Accepted gaps

- Dual-SIM picker waits for the phone to report a subscription id.
- Per-app notification allow list is enforced on the Mac side only, since the
  phone side has no equivalent filter.

## Later: iCloud sync

Only if the app is used from two Macs.
