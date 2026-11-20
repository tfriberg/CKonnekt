# KDE Connect protocol

Research for OsxConnect. Done 2026-11-18.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

Sources:
- <https://github.com/KDE/kdeconnect-kde> (desktop core, plugins)
- <https://github.com/KDE/kdeconnect-android> (phone side, authoritative for what the phone sends)
- <https://github.com/KDE/kdeconnect-ios> (existing Swift client, reference for Swift-side crypto)

## Findings

### Transport and framing

- Every packet is one line of compact JSON terminated by `\n`. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/networkpacket.cpp)
- Envelope shape: `{"id": <ms epoch>, "type": "<packet type>", "body": {...}}`. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/networkpacket.cpp)
- Binary payloads add two sibling keys: `payloadSize` (int, or -1 for an open stream) and `payloadTransferInfo` (object). [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/networkpacket.cpp)
- Protocol version is `8` (`NetworkPacket::s_protocolVersion`). [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/networkpacket.cpp)

### Discovery

- mDNS service type is `_kdeconnect._udp.local` on the desktop side, advertised as `_kdeconnect._udp` on Android. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/mdnshdiscovery.cpp) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- The mDNS **instance name is the device id**. This is deliberate: the resolver cannot see the TXT record before resolving, so the name alone must identify the device. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- TXT records: `id`, `name`, `type` (device class), `protocol` (protocol version as int). [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- The TXT record carries no certificate. The cert is only exchanged during pairing. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- UDP broadcast fallback: identity packet to `255.255.255.255:1716`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt)
- TCP port range: `1716` to `1764`. The listener walks the range until a bind succeeds, and advertises the chosen port. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt) [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- Payload transfer ports start at `1739`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt)

### Identity and pairing

- Packet types: `kdeconnect.identity` and `kdeconnect.pair`. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/networkpackettypes.h)
- UDP discovery identity body: `deviceId`, `deviceName`, `protocolVersion`, `tcpPort`. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/deviceinfo.h)
- Over TCP, the client sends an identity packet with `deviceId`, `deviceName`, `deviceType`, `protocolVersion`, `incomingCapabilities`, `outgoingCapabilities`, plus `targetDeviceId` and `targetProtocolVersion` to address a specific peer. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/deviceinfo.h)
- The identity packet is sent **in the clear** before TLS starts. The TLS session is then negotiated, and a second encrypted identity packet is exchanged inside it. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- Pairing packet body is a single boolean `pair`: `true` means "I want to pair", `false` means "reject". [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/pairinghandler.cpp)
- A pairing **request** also carries `timestamp` in Unix seconds; a pairing **accept** does not. That is how the two sides tell a request and an answer apart, since both use `pair: true`. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/pairinghandler.cpp) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/PairingHandler.kt)
- The clocks of the two devices must be within 30 seconds of each other. A request whose timestamp is further away is refused with "clocks are out of sync". [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/pairinghandler.cpp) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/PairingHandler.kt)
- Pairing is user-confirmed on the phone: the phone shows a prompt and the user must accept. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/pairinghandler.cpp)
- The requester waits 30 seconds for an answer. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/PairingHandler.kt)
- **Known asymmetry:** when the *phone* starts the pairing and the desktop accepts, the phone ignores the accept. Its handler drops a second `pair: true` while a request is open, and it does not look at the timestamp the way the desktop does. The desktop accepts anyway and marks itself paired, which is what `kdeconnect-kde` does. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/PairingHandler.kt)
- Each side generates a self-signed certificate whose **CN is its own device id**. After pairing, the peer's certificate is pinned and the TLS peer name is set to the device id. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- The desktop verifies that the certificate CN matches the device id in the identity packet, and aborts the connection on mismatch. This is the anti-impersonation check we must reproduce. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- For a known device the desktop sets the pinned certificate as the only CA and uses `VerifyPeer` with peer verify name = device id. For an unknown device it uses `QueryPeer` so the handshake completes and pairing can happen. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- The certificate is generated with OpenSSL on the C++ side, CN set explicitly, self-signed, with a validity window. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/sslhelper.cpp)

### The link to one device

- Both sides open a connection when they find each other, so there can be
  two connections to one device for a moment. The phone keeps **one link per
  device** and swaps the socket inside it. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLink.kt)
- The phone keeps the socket whose identity arrived **last**, and it closes
  the one it replaces. A socket that is closed after it was replaced does
  not take the link down: the phone compares the socket with the one in use
  before it reports the loss. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLink.kt)
- Every side sends its identity right after its handshake is done. So the
  socket the phone keeps is the one whose handshake finished **last on the
  other side**. Both sides have to make that same choice, or each side
  closes the socket the other one is using, and the link never settles. [V]
- The TLS client finishes its handshake a moment before the server. That
  moment is enough to turn the order around when the two handshakes
  overlap, so the choice cannot be made by the order the identities
  arrive. It is made by the order the handshakes finish. [V]
- The phone opens a connection to this Mac every time it hears the identity
  broadcast. The socket therefore gets replaced about every thirty seconds,
  which is what the desktop client does as well, and both sides cope with
  it by swapping the socket inside the link. [V]

### Plugin packet types

#### Notifications

- The phone sends `kdeconnect.notification` for every alert it shows. The
  fields are `id`, `appName`, `title`, `text`, `time`, `isClearable`,
  `silent`, `actions` and sometimes `requestReplyId` and `conversation`.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt)
- The time is a string of milliseconds since the epoch. [V]
- The icon of the app comes as a binary payload on a second connection. The
  text of the alert is always in the packet, so the payload can be skipped
  and the alert still shows. [V](https://raw.githubusercontent.com/KDE/kdeconnect-kde/master/core/backends/lan/landevicelink.cpp)
- The Mac asks the phone for the alerts it is showing with
  `kdeconnect.notification.request` and `request: true`. The phone then
  sends every alert in its shade. [V]
- A reply is `kdeconnect.notification.reply` with `requestReplyId` and
  `message`. [V](https://raw.githubusercontent.com/KDE/kdeconnect-kde/master/plugins/notifications/notificationsplugin.cpp)
- An action is `kdeconnect.notification.action` with `key` and `action`.
  The phone looks the action up by its **title**, so the title is what goes
  over the wire. [V]
- The two directions of a dismissal use different fields. The phone sets
  `isCancel: true` when the user dismisses an alert there. The Mac asks the
  phone to take an alert away with `kdeconnect.notification.request` and the
  `cancel` field. [V]

| Plugin | Packet type | Key body fields | Source |
| --- | --- | --- | --- |
| Identity | `kdeconnect.identity` | see above | [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/deviceinfo.h) |
| Pair | `kdeconnect.pair` | `pair` (bool) | [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/pairinghandler.cpp) |
| Clipboard | `kdeconnect.clipboard` | `content` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt) |
| Clipboard sync | `kdeconnect.clipboard.connect` | `timestamp`, `content` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt) |
| Clipboard file | `kdeconnect.clipboard.file` | payload | [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/clipboard/clipboardplugin.cpp) |
| Notification | `kdeconnect.notification` | `id`, `isCancel`, `isClearable`, `appName`, `time`, `silent`, `ticker`, `title`, `text`, `conversation`, `groupName`, `actions`, `requestReplyId`, `payloadHash` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt) |
| Notification request | `kdeconnect.notification.request` | `request` (bool) | [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/notifications/notificationsplugin.cpp) |
| Notification reply | `kdeconnect.notification.reply` | `requestReplyId`, `message` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt) |
| Notification action | `kdeconnect.notification.action` | `id`, `action` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt) |
| SMS bulk | `kdeconnect.sms.messages` | `messages` (array), `version` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS request | `kdeconnect.sms.request` | `threadId` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS conversations | `kdeconnect.sms.request_conversations` | none | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS conversation | `kdeconnect.sms.request_conversation` | `threadId` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS attachment | `kdeconnect.sms.attachment_file` | payload | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| Share | `kdeconnect.share.request` | `filename`, `number`, `url`, `text`, `open` | [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/share/shareplugin.cpp) |
| Share update | `kdeconnect.share.request.update` | progress | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/share/SharePlugin.kt) |
| Telephony | `kdeconnect.telephony` | `event` (`ringing`/`talking`/`missedCall`), `phoneNumber`, `contactName`, `phoneThumbnail`, `isCancel` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt) |
| Telephony mute | `kdeconnect.telephony.request_mute` | empty | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt) |
| Contacts | `kdeconnect.contacts.request_all_uids_timestamps` | none | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/contacts/ContactsPlugin.kt) |
| Contacts vCards | `kdeconnect.contacts.request_vcards_by_uids` | `uids` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/contacts/ContactsPlugin.kt) |
| Battery | `kdeconnect.battery` | `currentCharge` (int, percent), `isCharging` (bool), `thresholdEvent` (int) | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/battery/DeviceBatteryInfo.kt) |
| Ping | `kdeconnect.ping` | `message`, `echo` | [K] |
| Find my phone | `kdeconnect.findmyphone.request` | empty | [K] |
| Run command | `kdeconnect.runcommand` | `command` | [K] |
| SFTP | `kdeconnect.sftp` | `ip`, `port`, `user`, `password`, `path`, `startBrowsing` | [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/sftp/README) |

### SMS message object

Each entry in the `messages` array of `kdeconnect.sms.messages`: [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

| Field | Meaning |
| --- | --- |
| `addresses` | array of recipient addresses |
| `body` | message text |
| `date` | Unix epoch milliseconds |
| `type` | Android `Telephony.Sms.TYPE` |
| `read` | 1 when read |
| `threadId` | thread grouping key |
| `_id` | unique message id |
| `subscriptionId` | SIM subscription id, so dual-SIM is expressible |
| `event` | `0` received, `1` sent, `2` draft |
| `attachments` | optional array of attachment descriptors |

`subscriptionId` exists in the message object, which is how a dual-SIM picker becomes possible if the phone reports it. [V]

### File transfer

- The sender opens a **second** TLS socket on a separate port and streams raw bytes; the packet with `payloadTransferInfo` only carries the routing information. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/landevicelink.cpp)
- `payloadTransferInfo` contains at least `port`. The address is taken from the existing socket's peer address, so the transfer always goes back to the sender. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/landevicelink.cpp)
- The payload socket uses the same pinned TLS configuration as the control socket. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/landevicelink.cpp)
- Max packet size on Android is 32 MB, payload buffer 256 KB. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLink.kt)
- Resume is **not** part of the stock protocol. [U] Needs testing against the phone, but no resume token appears in any packet definition.

## Likes and dislikes

| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| KDE Connect desktop | Zero config, works with the phone out of the box, feature breadth | Looks like Plasma, not like a Mac app, no normal window on macOS, SMS UI is a Qt dialog | [V] the installed app is `LSUIElement=1` with no window |
| Bounce Connect | Native Mac feel, iMessage-style SMS, menu bar drop target | Needs a paid Android companion, closed protocol, call audio does not route to Mac | [V] `bounceconnect.app` |

Patterns: users love the native Mac feel and drop-a-file-on-the-menu-bar trick. Users dislike apps that need a second paid app. Our chance: native Mac feel without a paid companion.

## Feature matrix

| Feature | KDE Connect protocol | Bounce | Version one? |
| --- | --- | --- | --- |
| Notification mirror | yes | yes | yes |
| Inline notification reply | yes, via `requestReplyId` | yes | yes |
| Notification action buttons | yes | yes | yes |
| Dismiss sync | yes, via `isCancel` | yes | yes |
| Clipboard text | yes | yes | yes |
| Clipboard image | yes, via `kdeconnect.clipboard.file` | yes | yes |
| SMS read and send | yes | yes | yes |
| SMS attachments | yes | yes | later |
| Dual SIM picker | partial, `subscriptionId` present | yes | later |
| Contacts | yes, vCards | yes | yes |
| Call ring and missed alert | yes, notify only | yes, with accept and decline | yes, notify only |
| Answer or decline a call | **no packet exists** | yes | no |
| Mute the phone ringer | yes | yes | later |
| File transfer | yes | yes | yes |
| Transfer resume | no | yes | no |
| Remote file browser | yes, over SFTP | yes | later |
| Battery status | yes | yes | yes |
| Find my phone | yes | yes | yes |
| Media remote control | no, MPRIS is desktop-to-desktop | yes | no |
| QR pairing | no, but phone-side approval is one tap | yes | yes, one tap approval |

## Decisions

1. Speak standard KDE Connect, not a clone protocol. Bounce uses `_bounceandroid._tcp` and `_bounceconnect._tcp`, which only its own paid Android app speaks. Using the open KDE Connect protocol means the existing phone app works with no purchase and no second app. [V] strings from `/Applications/Bounce.app/Contents/MacOS/Bounce`
2. Implement the two-phase TLS handshake: plaintext identity, then TLS, then encrypted identity. The peer's certificate CN must equal the claimed device id, and we pin that certificate after pairing. Skipping the CN check would let any device impersonate another. [V]
3. Treat call handling as notify-only for version one. No packet type can accept or decline a call, and the stock phone app cannot be taught to do so without a fork. [V]
4. Ship resume support as a later milestone. The protocol has no resume token, so it must be built at the application layer over the raw payload socket. [U] test with a forced disconnect on a 2 GB file.
5. Use mDNS as the primary discovery path, with UDP broadcast on 1716 as a fallback, matching upstream. [V]
6. Use `NWListener` and `NWBrowser`. The app must be able to bind a specific port from the 1716 to 1764 range, which the App Sandbox prevents. [K]
7. Keep one connection per device and pick it the way the phone picks it: the connection whose handshake finished last. See "The link to one device" above. [V]
8. Keep the identity and the pinned certificates in the app's own folder under Application Support, with the folder at 0700 and the files at 0600. The login Keychain asks for permission on every launch, because the app is signed ad hoc and the signature changes with every build. [V]

## Open questions

- Does the phone's Android app send `subscriptionId` on this specific device and GrapheneOS build? Test: send an SMS request and inspect the message objects. If present, a dual-SIM picker is feasible.
- Does the phone expose a `kdeconnect.sftp` server that we can mount for the remote file browser? Test: send `kdeconnect.sftp` with `startBrowsing` and try an SFTP connection with the returned credentials.
- Does the phone report `isClearable` and `actions` for third-party apps like WhatsApp and Telegram? Test: trigger a notification on the phone and inspect the packet.
- Is the notification `text` field populated for apps that mark their content sensitive? Test: send a WhatsApp message and check for the "Sensitive notification content hidden" case.

## Closed questions

- Does the phone accept a connection that carries `targetDeviceId` and `targetProtocolVersion` in the plaintext identity? Yes, the phone checks the target and refuses a connection meant for another device. The desktop sends both when it opens a connection. [V]
- Does the phone send `subscriptionId` on this device? Not answered yet, the phone was paired and the SMS plugin was not reached.
- Is the UDP identity broadcast enough on its own? No. It finds the phone, but the mDNS path is what carries the host name. Both are needed, because the phone's Bonjour registration goes stale while its broadcast does not. [V]
