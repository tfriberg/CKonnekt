# KDE Connect protocol

Research for CKonnekt. Updated 2026-11-21.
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
- A packet is one line, so a reader has to have a limit for how long a line
  may be. The Mac drops a line that grows past 512 KB and recovers on the
  next newline, which is what keeps one oversized packet from taking the
  whole link down. The contacts of a phone with a thousand contacts do not
  fit in one packet, so they are asked for in batches. [V]

### Discovery

- mDNS service type is `_kdeconnect._udp.local` on the desktop side, advertised as `_kdeconnect._udp` on Android. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/mdnshdiscovery.cpp) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- The mDNS **instance name is the device id**. This is deliberate: the resolver cannot see the TXT record before resolving, so the name alone must identify the device. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- TXT records: `id`, `name`, `type` (device class), `protocol` (protocol version as int). [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- The TXT record carries no certificate. The cert is only exchanged during pairing. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt)
- UDP broadcast fallback: identity packet to `255.255.255.255:1716`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/LanLinkProvider.kt)
- The desktop client resolves the mDNS service to a **plain address** and dials that, never the name: "We can use the IP to connect so we don't need to store the '<hostname>.local.' address". IPv4 is preferred, then link-local IPv6, and a link-local address carries the interface it belongs to. The Avahi path does the same. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/mdnsh_wrapper.cpp) [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/avahi/avahidiscovery.cpp)
- Every sighting is dialled at the address the device was heard at, rate limited per device id (500 ms in the desktop client). There is no rule in the desktop client that keeps an older address over a newer one, and **no check for an existing link either**: `deviceDiscovered` dials a device it is already connected to, and `addLink` then resets the link with the fresh socket — the connection whose handshake finished last is the one both sides keep. That is what heals a link whose peer wedged: the wedged peer's kernel answers the TCP keepalive probes even though its app is gone, so the link looks alive and nothing but a fresh handshake replaces it. Measured live on 2026-12-19: the Mac held a link to a phone that had come back, heard it announce itself every few seconds, and never called it again, because the call rule said to leave a connected phone alone. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- The **phone** keeps the host name of the device it heard, in `MdnsDiscovery` and in `NsdResolveQueue`, and resolves it when it needs the device's address. The desktop client resolves the name to a plain address and throws the name away. So a name next to an address is what one side of the reference pair does, and the other side resolves it at once. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/MdnsDiscovery.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/backends/lan/NsdResolveQueue.kt)
- A connection that fails is answered with the identity datagram to the address that failed, so the peer can open a connection to this Mac instead of waiting to be called. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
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

### Is there a heartbeat?

- Dead-peer detection is TCP keepalive and nothing else. The desktop client
  sets `TCP_KEEPIDLE` to 30 s, `TCP_KEEPINTVL` to 10 s and `TCP_KEEPCNT` to
  3, and says "Detect dead connections in ~60s". CKonnekt uses the same three
  numbers, because the reference value is the one to match.
  [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/lan/lanlinkprovider.cpp)
- There is **no** `kdeconnect.battery.request` packet. The battery report is
  pushed by the phone, so it cannot be asked for and cannot serve as a
  heartbeat. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/battery/BatteryPlugin.kt) [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/battery/batteryplugin.cpp)
- `kdeconnect.notification.request` is **not** a heartbeat. The phone answers
  it only when it actually has notifications to send.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt)
- `kdeconnect.ping` is **not** a round trip. It makes the *receiver* show a
  ping; the sender shows nothing, and the phone never mirrors its own
  package's notifications.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/ping/PingPlugin.kt)
- So a phone that goes away without a goodbye can only be found out about by
  a timeout or by a round trip the phone always answers. Neither reference
  client has a quiet packet for that, and a probe of our own would be a
  packet the phone does not know about.

### Plugin packet types

#### Notifications

- The phone sends `kdeconnect.notification` for every alert it shows. The
  fields are `id`, `appName`, `title`, `text`, `time`, `isClearable`,
  `silent`, `actions` and sometimes `requestReplyId`, `conversation` and
  `groupName`.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt)
- The conversation is a list of **objects**, each with a `sender` and a
  `content`, not a list of strings. The Android phone app writes them with
  `put("sender", …)` and `put("content", …)`, and the stock desktop client
  reads them with `object.value("sender")` and `object.value("content")`.
  [V](https://raw.githubusercontent.com/KDE/kdeconnect-kde/master/plugins/notifications/notification.h)
- A notification that carries a conversation shows the **whole conversation**
  in the body, not only the last message. Every message gets the name of its
  sender in front of it, unless the message before it came from the same
  person. The first message does not repeat the title, because the title is
  usually the name of the sender.
  [V](https://raw.githubusercontent.com/KDE/kdeconnect-kde/master/plugins/notifications/notification.cpp)
- The phone sends the alerts it already had when the Mac asks for them with
  `silent: true`. The stock desktop client keeps those in its list and shows
  no popup for them, so a repeated alert never sounds again.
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
- **The phone never sends its own alerts.** The Android plugin returns early
  for its own package, so the KDE Connect notification in the phone's shade
  never reaches the Mac and carries no buttons. The buttons on the Mac come
  from the alert of another app.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt)
- **A button is the title of an action the alert itself carries.** The phone
  sends the titles of the alert's actions in `actions`, and the Mac sends the
  title back in `kdeconnect.notification.action`. Two kinds of action never
  arrive: an action that opens an activity (such as **Answer** on Android 12
  and later), and an action that is a direct reply. A direct reply comes on
  its own, as `requestReplyId`, and the Mac answers it with
  `kdeconnect.notification.reply` and the `message`.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt)
- **A private alert reaches the Mac without its content.** Android hides the
  title, the text and the actions of an alert that is marked private, so
  there is nothing for the Mac to show. The phone can also be told to leave
  the content of one app out, and then the Mac gets the app's name and its
  actions but no title and no text.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt)

| Plugin | Packet type | Key body fields | Source |
| --- | --- | --- | --- |
| Identity | `kdeconnect.identity` | see above | [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/deviceinfo.h) |
| Pair | `kdeconnect.pair` | `pair` (bool) | [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/backends/pairinghandler.cpp) |
| Clipboard | `kdeconnect.clipboard` | `content` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt) |
| Clipboard sync | `kdeconnect.clipboard.connect` | `timestamp`, `content` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt) |
| Clipboard file | `kdeconnect.clipboard.file` | `filename`, payload | [V](https://invent.kde.org/network/kdeconnect-kde/-/raw/master/plugins/clipboard/clipboardplugin.cpp) |
| Notification | `kdeconnect.notification` | `id`, `isCancel`, `isClearable`, `appName`, `time`, `silent`, `ticker`, `title`, `text`, `conversation`, `groupName`, `actions`, `requestReplyId`, `payloadHash` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt) |
| Notification request | `kdeconnect.notification.request` | `request` (bool) | [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/notifications/notificationsplugin.cpp) |
| Notification reply | `kdeconnect.notification.reply` | `requestReplyId`, `message` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt) |
| Notification action | `kdeconnect.notification.action` | `id`, `action` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/notifications/NotificationsPlugin.kt) |
| SMS messages | `kdeconnect.sms.messages` | `messages` (array), `version` (2) | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS send | `kdeconnect.sms.request` | `version` (2), `messageBody`, `addresses` (`address`), `subID` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS conversations | `kdeconnect.sms.request_conversations` | none | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS conversation | `kdeconnect.sms.request_conversation` | `threadID` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS attachment request | `kdeconnect.sms.request_attachment` | `part_id`, `unique_identifier` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| SMS attachment | `kdeconnect.sms.attachment_file` | `filename`, payload | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) |
| Share | `kdeconnect.share.request` | `filename`, `number`, `url`, `text`, `open` | [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/share/shareplugin.cpp) |
| Share update | `kdeconnect.share.request.update` | progress | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/share/SharePlugin.kt) |
| Telephony | `kdeconnect.telephony` | `event` (`ringing`/`talking`/`missedCall`), `phoneNumber`, `contactName`, `phoneThumbnail`, `isCancel` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt) |
| Telephony mute | `kdeconnect.telephony.request_mute` | empty | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt) |
| Contacts | `kdeconnect.contacts.request_all_uids_timestamps` | none | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/contacts/ContactsPlugin.kt) |
| Contacts vCards | `kdeconnect.contacts.request_vcards_by_uid` | `uids` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/contacts/ContactsPlugin.kt) |
| Battery | `kdeconnect.battery` | `currentCharge` (int, percent), `isCharging` (bool), `thresholdEvent` (int) | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/battery/DeviceBatteryInfo.kt) |
| Ping | `kdeconnect.ping` | `message`, `echo` | [K] |
| Find my phone | `kdeconnect.findmyphone.request` | empty | [K] |
| Run command | `kdeconnect.runcommand` | `command` | [K] |
| SFTP request | `kdeconnect.sftp.request` | `startBrowsing` (bool) | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sftp/SftpPlugin.kt) |
| SFTP answer | `kdeconnect.sftp` | `ip`, `port`, `user`, `password`, `path`, `multiPaths`, `pathNames`, `errorMessage` | [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sftp/SftpPlugin.kt) |

### SMS packets

The phone is asked for its texts with three different packets. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt)

| Ask | Body | Answer |
| --- | --- | --- |
| `kdeconnect.sms.request_conversations` | nothing at all | one `kdeconnect.sms.messages` per conversation, each with the newest message of that conversation |
| `kdeconnect.sms.request_conversation` | `threadID` (a number), optionally `rangeStartTimestamp` and `numberToRequest` | one `kdeconnect.sms.messages` with the messages of that thread |
| `kdeconnect.sms.request` | `version: 2`, `messageBody`, `addresses: [{address}]`, optionally `subID` | the phone sends the text, then echoes it in `kdeconnect.sms.messages` |

Three things in these packets are easy to get wrong, and each one cost a live test:

- The conversation is asked for with `threadID`, with a capital D. The
  messages themselves carry `thread_id`, with an underscore. [V]
- The thread id is a **number**. A number sent as a string is a different
  key, so the phone answers with nothing. [V]
- Which way a message went is in `type`, the Android SMS message type: 1 is
  the inbox, 2 sent, 3 a draft, 4 on its way out, 5 failed, 6 queued. The
  `event` field is **not** the direction: it is a set of flags about the
  message itself, 1 for "this one has a text" and 2 for "this one has more
  than one recipient". The phone sets 1 on every text message, whichever way
  it went, so a message without a type is taken to be one that came in.
  [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

The phone never sends a separate delivery acknowledgement for a text. Its send
path ends with a "notify the other end" note, and the only status CKonnekt
can observe is the echo of the phone's own SMS-provider records: the text
lands in the phone's SMS database, and the phone pushes what changed. A text
that never produces a matching row is never echoed. The app therefore shows
**Sent from Mac** when the request leaves the Mac and **Android status
unavailable** after a short wait. It does not claim that the text failed: the
text may still deliver, so **Send again** can deliver a duplicate.
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SmsMmsUtils.kt)
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt)

Android type 2 means that Android's local SMS provider classified the row as
sent. It does **not** prove that the recipient's phone received the text, and
KDE Connect does not relay the carrier's separate delivery-report field. The
user-facing wording is therefore **Android reported sent**, not "delivered".
Types 4 and 6 mean that Android's provider is still working on the row, so
the app shows **Android is sending**; type 5 means **Android reported
failure**. No tap or confirmation on the phone is needed: the database
observer relays the status automatically when Android exposes the row.
GrapheneOS does not change this protocol path; stock Android telephony and
KDE Connect's database observer determine the result.
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

The request and the echo have no Mac attempt id. CKonnekt therefore matches an
echo to a local attempt by its exact Android provider id and compatible
recipient address. A retry that starts after an earlier attempt timed out
before its provider id was known is inherently ambiguous: a later matching
provider row may belong to either attempt. The app keeps one bubble and leaves
that attempt **Android status unavailable** instead of guessing that the row
proves the retry was sent.
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt)

**How the sent status is managed.** There is no status packet to poll. The
status *is* the Android provider row: the phone writes the row when its
telephony layer sends, and the row's `type` says where the text got to. The
phone's own observer on the messages database pushes the rows that changed, so
the status usually arrives without the desktop asking anything. When the
desktop does ask, it asks for conversations — `sms.request_conversations` for
the newest message of every conversation, `sms.request_conversation` for one
thread with a range — and the rows come back in the same `sms.messages`
packet. The stock desktop client draws no bubble of its own for a text it
sent: it sends the request and the row that comes back is the text in the
conversation. Its own timer does not look for a status; it pages in more
messages and re-fetches the pending items when the phone reconnects.
[V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/sms/smsplugin.cpp)
[V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/sms/conversationsdbusinterface.cpp)
[V](https://github.com/KDE/kdeconnect-kde/blob/master/smsapp/conversationmodel.cpp)

**The stock desktop client has no delivery-status model.** It reads the
Android `type` field and uses it for one thing only: which side of the
conversation a message is drawn on. `ConversationMessage::isOutgoing()` in
`models/conversationmessage.cpp` returns true for sent, outbox, draft, failed
and queued, `smsapp/conversationmodel.cpp` puts that into one role,
`FromMeRole`, and `smsapp/qml/ConversationDisplay.qml` uses it as
`sentByMe: model.fromMe`. There is no bubble of the desktop's own for a text
typed into its composer, no spinner, no "sent" or "failed" label, no "Send
again" button, and no status of its own to poll. The desktop's only repeated
request is `requestConversation` / `updateConversation`, which fetch **new
messages**, not a status. A text the desktop sent therefore shows up only when
the phone's own row comes back — and if the phone filed that row as an inbox
row, the desktop shows the text as a message that came *in*, with no word
about it having been sent.
[V](https://github.com/KDE/kdeconnect-kde/blob/master/models/conversationmessage.cpp)
[V](https://github.com/KDE/kdeconnect-kde/blob/master/smsapp/conversationmodel.cpp)
[V](https://github.com/KDE/kdeconnect-kde/blob/master/smsapp/qml/ConversationDisplay.qml)

CKonnekt's ladder — **Waiting for the phone**, **Sent from Mac**, **Android
is sending**, **Android reported sent**, **Android reported failure**,
**Not sent**, **Android status unavailable** — is therefore CKonnekt's own and
is deliberately richer than the reference. What is *not* CKonnekt's own is the
evidence under every state above **Sent from Mac**: it is the phone's own
provider row, exactly as in the reference. CKonnekt adds the local bubble, the
30-second wait, the wording and the one rule the reference does not need
because it has no local bubble to protect: a text the phone never confirmed is
never sent again on the Mac's own.

The phone's rows come **newest first** (`DATE DESC`). That is what lets two
texts with the same words be told apart: the newest row belongs to the newest
attempt, and the older bubble keeps waiting for its own row.
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

**A text that arrives over the network is an incoming message on the phone.**
A text sent to the phone's **own number** is received by the phone like any
other message, so the phone's provider row for it has type 1 and not type 2.
The phone's own copy of such a text is therefore not a sent copy, and it can
never confirm the Mac's bubble. This is what the live session on 2026-12-02
ran into: the test texts went to the phone's own number, the phone's rows held
them as incoming rows, and no bubble was ever confirmed.
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

**The phone's own copy of a text the Mac sent is the same text.** In a
conversation with the phone's own number the network delivers the text back to
the phone, and the phone's provider writes an **inbox** row for it. That row is
the phone's own copy of the text the Mac sent. The stock desktop client shows
that row and nothing else: it has no bubble of its own, so the text appears
once, as a message that came in. CKonnekt draws its own bubble, so it has to
say what to do with the row. The row joins the bubble it belongs to: the same
words, the same conversation, and the row comes back while the phone is still
answering for that text. The bubble then says **The phone has this text**, and
the conversation shows the text once.

The rule is narrow on purpose. Nothing in the protocol says that a row is the
phone's copy of a text the Mac sent: there is no request id in the SMS request
and none in the echo. Android's provider writes the row as an incoming
message, and a reply with the same words looks exactly the same. The row is
therefore joined to a bubble only when it comes back within two minutes of the
send, while the phone is still answering for it, and only when one bubble can
own it. A row that arrives later stays a message of its own.

**Neither reference client sends a text twice.** The stock desktop client sends
one `kdeconnect.sms.request` and has no queue and no retry: `Device::sendPacket`
drops the packet when there is no link, and the SMS plugin sends once. The
stock Android client receives the request, calls `SmsMmsUtils.sendMessage`, and
that calls `Transaction.sendNewMessage(message, save = true)` once. It catches
everything that can go wrong and writes it to its own log; the other side is
never told. There is no packet that says "I never got your text", so nothing
on the wire can tell the sender that a resend is safe.
[V](https://github.com/KDE/kdeconnect-kde/blob/master/core/device.cpp)
[V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/sms/smsplugin.cpp)
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt)
[V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SmsMmsUtils.kt)

### Contacts packets

The phone is asked for its contacts in two steps. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/contacts/ContactsPlugin.kt)

| Ask | Body | Answer |
| --- | --- | --- |
| `kdeconnect.contacts.request_all_uids_timestamps` | nothing at all | `kdeconnect.contacts.response_uids_timestamps` |
| `kdeconnect.contacts.request_vcards_by_uid` | `uids`: a list of ids | `kdeconnect.contacts.response_vcards` |

Both answers carry the ids as a list of words under `uids`, and then **one
field per contact**, with the id as the name of the field. In the first
answer the value is the time the contact last changed; in the second it is
the vCard text. [V]

```json
{"uids": ["1", "3"], "1": 1700000000000, "3": 1700000001000}
{"uids": ["1"], "1": "BEGIN:VCARD\nVERSION:3.0\nFN:John Smith\n..."}
```

Three things about these packets are easy to get wrong:

- **The request type is in the singular:** `kdeconnect.contacts.request_vcards_by_uid`.
  The constant in the phone's source is named `..._BY_UIDS`, but the string
  it holds has no `s`. The phone only reads the string, so the plural form
  is answered with silence. [V]
- The ids are **words**, not numbers, in both directions. [V]
- One request for every contact does not work. A phone with a thousand
  contacts answers with a packet of several megabytes, which no reader can
  take in one piece. The ids are asked for in batches of fifty, and the
  phone answers with one packet for each batch. [V]

The phone keeps the time a contact last changed, so only the contacts that
changed have to be asked for again. The `REV` line of the vCard holds the
same time, and the card carries the phone's own id in
`X-KDECONNECT-ID-DEV-<device id>`. [V]

The phone only answers when it has been allowed to. It lists the plugin in
its capabilities even when the plugin is off, and it needs the
`READ_CONTACTS` permission **and** the user's agreement, per device, in the
plugin's settings. [V]

On GrapheneOS the permission can be replaced by Contact Scopes, which let
the phone see only part of the address book. See "The phone runs
GrapheneOS" below. [V]

### The cards the phone sends

The card in the answer is the vCard the phone's own contacts provider
writes, and it is version 2.1. A card from a test phone, with the name and
the number made up so that nobody can be called by accident:

```text
BEGIN:VCARD
VERSION:2.1
N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:;=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74;;;
FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74
TEL;PREF:202-555-0100
END:VCARD
```

Three things in that card catch a reader out:

- **A name with letters outside plain ASCII comes quoted-printable.** Every
  byte is written as `=XX`, and the character set is named in the property,
  as `CHARSET=UTF-8`. The name of the shop above is `Blåbärshuset`. Read
  as it comes, the Mac shows `=42=6C=C3=A5=62`.
- **The lines end with a carriage return and a line feed.** In Swift those
  two are one character, so a reader that splits on a line feed alone sees
  the whole card as one line and finds no name in it.
- **A long line is folded.** A photograph is written in pieces, and every
  piece but the first starts with a space. The pieces are one line.

A long name is cut in a fourth way, with a `=` at the end of the line and
the rest of the value in the line under it. The `=` says the value goes on,
and the next line is part of it, not a property of its own:

```text
FN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=C3=85=74=65=72=76=69=6E=6E=69=6E=67=73=63=65=6E=74=72=61=6C=20=53=C3=
=B6=64=72=61=20=4D=C3=A5=6C=65
```

Read as two lines, the name comes out as `Återvinningscentral SÃ`, with the
last letter cut in half. [V]

The phone adds two lines of its own to every card: `REV`, the time the
contact last changed, and `X-KDECONNECT-ID-DEV-<device id>`, the id the
Mac asks the card for. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/contacts/ContactsPlugin.kt)

### One number, written in different ways

The phone writes a number the way the network gives it: `+12025550101`.
A person writes the same number the way they dial it: `02025550101`. The
phone can hold both as two different conversations, so the Mac has to know
that they are one number, or the list has a conversation twice and the
contacts do not line up with it.

The rules are the ones a phone's own contact list uses:

- the `00` in front of a country code is an international prefix,
- the `0` in front of a national number is a trunk prefix,
- two numbers that both carry a country code are only the same when they
  agree all the way, so `+12025550101` and `+447700900001` stay two numbers,
- when only one carries a country code, the last nine digits are compared,
  because that is the part both of them have,
- an address that is not a number at all is the name a service gives its
  messages, such as `Telegram`, and two of the same name are the same
  conversation. [V]

### Clipboard images

- The desktop client sends an image on the clipboard as `kdeconnect.clipboard.file`
  with the picture as payload and the name of the file in `filename`. [V](https://invent.kde.org/network/kdeconnect-kde/-/raw/master/plugins/clipboard/clipboardplugin.cpp)
- It only does so when the phone's identity packet says it accepts that
  packet type, so the phone's capabilities have to be kept. [V]
- **The Android app does not accept it.** Its clipboard plugin lists only
  `kdeconnect.clipboard` and `kdeconnect.clipboard.connect`, and its
  clipboard listener reads text only. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardListener.kt)

So an image cannot reach the Android clipboard at all. The packet is still
worth sending, because a phone that does accept it gets the picture, and a
phone that does not gets the picture as a shared file, which it can open and
pass on.

### Who asks for the clipboard

- `kdeconnect.clipboard.connect` carries `send` in the desktop client: the
  field says "send me your clipboard". The desktop client sends it when the
  user turns clipboard sharing on, and answers it with its own clipboard when
  the other side asks. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/plugins/clipboard/clipboardplugin.cpp)
- **The Android app ignores `send`.** It reads `timestamp` and `content` from
  the connect packet, and sets its clipboard when the packet carries content.
  It never asks the other side for its clipboard. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt)
- The Android app pushes its clipboard when its clipboard plugin is made, and
  when the user taps "Send clipboard" in the plugin page. On Android 10 and
  later it cannot watch the clipboard by itself, so that button is the way the
  phone's clipboard goes to the computer. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardPlugin.kt)
- The Android app writes what it receives to the system clipboard, so the
  computer's text can be pasted there. It says nothing about it: no toast,
  no notification. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/clipboard/ClipboardListener.kt)

So the explicit paste on the phone is driven from the computer: the user
sends, and the phone holds the text on its clipboard until it is pasted. A
phone that asks with `send` turned on is answered at once.

The `timestamp` in a connect packet belongs to the phone that sent it. When
CKonnekt accepts clipboard values from several phones, it compares a phone
timestamp only with an earlier timestamp from that same phone. It never
compares a phone clock with the Mac clock. The Mac's own clipboard freshness
uses a separate Mac timestamp.

### The phone's file server

- The Mac asks with `kdeconnect.sftp.request` and `startBrowsing: true`. The
  answer comes back as `kdeconnect.sftp`. Asking with `kdeconnect.sftp` and a
  body of its own does nothing: the phone only reads the request packet. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sftp/SftpPlugin.kt)
- The answer holds `ip`, `port`, `user` and `password`, the folder `path`,
  and, when the phone shares more than one place, `multiPaths` and
  `pathNames`. A phone that will not share says why in `errorMessage`. [V]
- The server is a plain SSH server speaking SFTP, so the system `sftp`
  program can talk to it. The password is handed over through `SSH_ASKPASS`
  and never written down. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sftp/SimpleSftpServer.kt)

The listing from the phone's own server has three quirks, each of which
looked like a broken folder the first time it was seen:

- **The program says "Password authentication" on its way in.** That is
  normal chatter from the SSH client, not a complaint from the server. [V]
- **The server gives only the name of each file**, with no path in front of
  it, so the path has to be made from the folder that was asked for. [V]
- **A file's mode can be `----------`**, and a folder's `d---------`, because
  the phone's server has no permissions of its own to report. The kind is
  the first letter of the mode, so the listing still tells file from
  folder. [V]

A folder with nothing in it gives no rows at all, and that is not an
error either. A path that is not there gives `Can't ls: "..." not found`,
which is. [V]

The password can be used more than once, and the port and the password
change every time the phone answers `kdeconnect.sftp.request`. The answer
that comes back is the one to use, so the app asks again when the link
comes up and keeps the newest answer. [V]

### Calls

- The phone's telephony plugin reports the calls that come in and can mute
  its ringer. The only packet it reads is `kdeconnect.telephony.request_mute`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt)
- **There is no packet that places a call on the phone.** A call from the
  Mac therefore has to be placed by the Mac, with the system's own phone
  app, and the number is copied as the way to it when there is no such app.
- **There is no packet for the phone's call log either.** The history on
  the Mac is what the Mac has seen the phone report, so it starts empty and
  fills up as calls happen. [V]
- **There is no call id either.** The phone reports a state change, not a
  particular call. The end of a call is the previous event again with
  `isCancel: true`; a `missedCall` follows only when that previous event
  was `ringing`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt)
- The event is one of `ringing`, `talking` and `missedCall`. The phone
  sends `isCancel` as the **word** `"true"`, not as a boolean, so a reader
  that only knows booleans misses the end of a call. [V]
- The plugin needs the **Phone** and **Call log** permissions on the phone.
  Without them it never starts, and no telephony packet is ever sent, even
  though the phone still advertises the packet types. See "The phone runs
  GrapheneOS" below. [V]

The calls the phone reports, in the order the events arrive:

| Event | What the Mac shows |
| --- | --- |
| `ringing` | an alert, and a call in the history that is ringing |
| `talking` | the call in the history becomes answered |
| `isCancel` | the call in the history is over |
| `missedCall` | an alert, and a call in the history that was missed |

A call that rang and was never answered is a missed call, so the end of a
ringing call is recorded as one. The Mac has to match the number by its
normalized form rather than by its text, because the same call may be
written with a country code, a trunk zero, or spaces in another event.
There is no way to ask whether a call is still running after a restart, so
an active row is retired when the app starts again. A `missedCall` may only
change the ringing call that ended in the current session; otherwise an
old ended row from the store could be turned into a new missed call.

### The phone runs GrapheneOS

The phone this was tested on runs **GrapheneOS**, not stock Android. The
protocol on the wire is the same, but the permission model has an extra
twist, and it decides what a missing feature actually means. [V]

**Contact Scopes.** On Android, contact access is one permission for
everything. GrapheneOS offers **Contact Scopes** as an alternative: with
them switched on, the app is made to *look* as if it has the Contacts
permission, but sees nothing at all until the user grants read access to
some contacts, to contact groups, or to contact data (phone numbers and
e-mail addresses, each kind on its own; names come along for free).
Writing contacts is blocked outright. [V](https://grapheneos.org/usage#contact-scopes)

The phone's contacts plugin asks for `READ_CONTACTS` and checks it with
`ContextCompat.checkSelfPermission`, so with Contact Scopes on the check
passes and the plugin answers — with whatever the scopes let it see. A
phone whose scopes allow nothing answers with an empty contact list, which
looks exactly like a phone with no contacts. [V]

**The telephony plugin needs two permissions, and without them it never
starts.** `READ_PHONE_STATE` and `READ_CALL_LOG` are the required
permissions of the telephony plugin; `READ_CONTACTS` is an optional one.
The phone puts a plugin whose required permissions are missing into a
"without permissions" bucket and never calls `onCreate()` on it, so its
broadcast receiver is never registered and **not one `kdeconnect.telephony`
packet is ever sent**. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/Device.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/telephony/TelephonyPlugin.kt)

`READ_CONTACTS` is only optional, and it decides what the packet looks
like: with it, the phone looks the number up and sends `contactName` (and
`phoneThumbnail`); without it, the phone puts the **number itself** in
`contactName`, so the Mac sees the number twice — once in `phoneNumber`
and once in `contactName`. A reader that takes `contactName` for a name
shows a number where a name should be. [V]

**The capabilities say nothing about permissions, or about plugins being
on.** The phone's identity packet carries the capabilities of every
plugin that is *compiled into the app*, taken straight from the packet
types each one declares. The user may have switched a plugin off, and
the permissions may be missing, and the packet types are still
advertised. The phone on this desk advertises `kdeconnect.telephony`
among the packet types it sends and `kdeconnect.telephony.request_mute`
among the types it accepts, and it does so even when the telephony
plugin cannot send a thing. So the Mac cannot tell "not allowed" from
"not there", and the empty page has to say where to say yes on the phone
instead of pretending to know. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/PluginFactory.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/DeviceHelper.kt)

The phone says what is missing, in its own words, when the plugin is
switched on:

- "To see phone calls on the desktop you need to give permission to phone
  call logs and phone state"
- "To see a contact name instead of a phone number you need to give access
  to the phone's contacts" [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/res/values/strings.xml)

On the phone the two permissions sit under **Settings → Apps → KDE
Connect → Permissions**, as **Phone** and **Call log**. The names are
Android's own; the place is where AOSP keeps an app's permissions.
[K]

### SMS message object

Each entry in the `messages` array of `kdeconnect.sms.messages`: [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

| Field | Meaning |
| --- | --- |
| `addresses` | array of `{"address": "..."}`, one for each party but the phone's own number |
| `body` | message text |
| `date` | Unix epoch milliseconds |
| `type` | Android `Telephony.Sms.TYPE`: 1 inbox, 2 sent, 3 draft, 4 outbox, 5 failed, 6 queued |
| `read` | 1 when read |
| `thread_id` | thread grouping key, a number |
| `_id` | unique message id |
| `sub_id` | SIM subscription id, so dual-SIM is expressible. Optional |
| `event` | flags: 1 for "this one has a text", 2 for "this one has more than one recipient". Not the direction |
| `attachments` | optional array of attachment descriptors |

The packet itself carries `version: 2` and the `messages` array. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/helpers/SMSHelper.kt)

An MMS message can carry an `attachments` array. Each attachment has a
`part_id`, a `mime_type`, a `unique_identifier`, and often an
`encoded_thumbnail` with a small base64 preview. The full file stays in the
phone's message database. The Mac asks for it with
`kdeconnect.sms.request_attachment`, carrying the same `part_id` and
`unique_identifier`; the phone answers with `kdeconnect.sms.attachment_file`,
whose `filename` is the unique identifier and whose bytes arrive over the
payload socket. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SMSPlugin.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SmsMmsUtils.kt)

`subscriptionId` exists in the message object, which is how a dual-SIM picker becomes possible if the phone reports it. [V]

### Remote input, presenter, and media control

These are three phone-side controls over five packet types. The same packet
type can have opposite meanings in different plugins, so the capability
direction matters. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/PluginFactory.kt)

| Packet type | CKonnekt advertises | Meaning |
| --- | --- | --- |
| `kdeconnect.mousepad.request` | incoming | The phone asks the Mac to move or click the pointer, scroll, or type a key. |
| `kdeconnect.mousepad.keyboardstate` | outgoing | The Mac tells the phone that remote keyboard input is available. |
| `kdeconnect.presenter` | incoming | The phone moves the pointer shown over a presentation. |
| `kdeconnect.mpris.request` | incoming | The phone asks the Mac to list or control its media player. |
| `kdeconnect.mpris` | outgoing | The Mac describes the media player to the phone. |

A remote input packet can carry relative movement (`dx`, `dy`), an absolute
position (`x`, `y`), the mouse flags `singleclick`, `doubleclick`,
`middleclick`, `rightclick`, `singlehold`, `singlerelease`, and `scroll`,
text in `key`, a numeric `specialKey`, and the modifiers `ctrl`, `alt`,
`shift`, and `super`. A valid special key takes precedence over text.
[V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/mousepad/macosremoteinput.mm)

Most presenter buttons are mouse input requests, not presenter packets:
Next is special key 9 (Page Down), Previous is 8 (Page Up), Fullscreen is
25 (F5), Exit is 14 (Escape), and the zoom buttons are Control-Plus and
Control-Minus. A Mac that reads only `kdeconnect.presenter` would show the
pointer but leave every button inactive. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/presenter/PresenterPlugin.kt)

The presenter movement is normalized. It starts at `(0.5, 0.5)`, adds `dx`
and `dy * screenWidth / screenHeight`, and clamps both values to the screen.
The desktop pointer hides shortly after the movement stops. [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/presenter/presenterplugin.cpp)

For media control, macOS exposes one player called `Current Player`. The
player list is sent in `kdeconnect.mpris` with `playerList`,
`fallbackPlayer`, and `supportAlbumArtPayload: false`. Play, Pause, and
PlayPause use the macOS Play media key; Next and Previous use the Next and
Previous media keys. The player status offers Play, Next, and Previous, and
reports volume as `-1` because the system media keys do not expose it.
[V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/mpriscontrol/mpriscontrolplugin-macos.mm)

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
| Clipboard image | yes, via `kdeconnect.clipboard.file`, but the Android app reads text only | yes | yes, as a shared file on Android |
| SMS read and send | yes | yes | yes |
| SMS attachments | yes | yes | yes, received |
| Dual SIM picker | partial, `subscriptionId` present | yes | later |
| Contacts | yes, vCards | yes | yes |
| Call ring and missed alert | yes, notify only | yes, with accept and decline | yes, notify only |
| Call history | no packet for a log, only the calls the Mac has seen | yes | yes, from the events |
| Answer or decline a call | **no packet exists** | yes | no |
| Place a call on the phone | **no packet exists** | yes, with its own app | no, the Mac dials for itself |
| Mute the phone ringer | yes | yes | later |
| File transfer | yes | yes | yes |
| Transfer resume | no | yes | no |
| Remote file browser | yes, over SFTP | yes | later |
| Battery status | yes | yes | yes |
| Find my phone | yes | yes | yes |
| Remote pointer and keyboard | yes, `kdeconnect.mousepad.request` | yes | yes, needs Accessibility |
| Presentation pointer | yes, `kdeconnect.presenter` | yes | yes |
| Media remote control | yes, `kdeconnect.mpris.request` and `kdeconnect.mpris` | yes | yes, system media keys |
| QR pairing | no, but phone-side approval is one tap | yes | yes, one tap approval |

## Decisions

1. Speak standard KDE Connect, not a clone protocol. Bounce uses `_bounceandroid._tcp` and `_bounceconnect._tcp`, which only its own paid Android app speaks. Using the open KDE Connect protocol means the existing phone app works with no purchase and no second app. [V] strings from `/Applications/Bounce.app/Contents/MacOS/Bounce`
2. Implement the two-phase TLS handshake: plaintext identity, then TLS, then encrypted identity. The peer's certificate CN must equal the claimed device id, and we pin that certificate after pairing. Skipping the CN check would let any device impersonate another. [V]
3. Treat call handling as notify-only for version one. No packet type can accept or decline a call, and the stock phone app cannot be taught to do so without a fork. [V]
4. Place a call from the Mac, not on the phone. No packet type places a call, so the Call action opens the number with the system's own phone app, and the number is copied when there is no such app. [V]
5. Ship resume support as a later milestone. The protocol has no resume token, so it must be built at the application layer over the raw payload socket. [U] test with a forced disconnect on a 2 GB file.
6. Use mDNS as the primary discovery path, with UDP broadcast on 1716 as a fallback, matching upstream. [V]
7. Use `NWListener` and `NWBrowser`. The app must be able to bind a specific port from the 1716 to 1764 range, which the App Sandbox prevents. [K]
8. Keep one connection per device and pick it the way the phone picks it: the connection whose handshake finished last. See "The link to one device" above. [V]
9. Keep the identity and the pinned certificates in the app's own folder under Application Support, with the folder at 0700 and the files at 0600. The login Keychain asks for permission on every launch, because the app is signed ad hoc and the signature changes with every build. [V]
10. Ask the phone for its contacts in batches of fifty, and keep the time each contact last changed, so only the contacts that changed are asked for again. One request for every contact answers with a packet of megabytes, which no reader can take in one piece. [V]
11. Match a number by its digits, not by its spelling, so one number is one conversation and one contact, however the phone and the person wrote it. The country code decides when two numbers are the same, so `+1` and `+44` numbers never are. [V]
12. Keep the calls the phone reports in a history of their own. The protocol has no packet for a call log, so the history is what the Mac has seen, and it says so when it is empty. [V]
13. Read a missing capability as "the phone may not be allowed", and say where to fix it on the phone. The phone advertises the packet types of every plugin it was built with, so the Mac cannot tell a missing permission from a missing plugin. [V]
14. Keep the name a device announces beside the address it was heard at, and try the name when the address cannot be reached. The desktop client resolves the name to an address at once, and the phone keeps the name and resolves it when it needs the device; a name next to an address is what the reference pair does between them. Without it the Mac can only ever dial the address a phone has left — the live session on 2026-12-01 watched the phone move from 192.168.1.231 to 192.168.1.134 while the Mac kept calling the old address. The answer for a name that did not work is forgotten, so the next try asks the network again. [V]
15. Never send a text that was on the wire again on the Mac's own. A packet that left the Mac may have reached the phone, and the only proof is the phone's own rows, which do not always hold the text: a text to the phone's own number comes back as an incoming row, and a phone may keep a message outside the database the rows come from. Neither reference client sends a text twice, and there is no packet that says "I never got it". Only a text that never left the Mac waits in the queue and goes out by itself; a text that was on the wire keeps its state, waits for the phone's rows, and is sent again by the user alone. The live session on 2026-12-02 sent seven texts twice because the Mac had put them back in the queue and sent them again when the phone's rows did not hold them. [V]

## Open questions

- Does the phone's Android app send `sub_id` on this specific device and GrapheneOS build? Test: send an SMS request and inspect the message objects. If present, a dual-SIM picker is feasible.
- Does the phone report `isClearable` and `actions` for third-party apps like WhatsApp and Telegram? Test: trigger a notification on the phone and inspect the packet.
- Is the notification `text` field populated for apps that mark their content sensitive? Test: send a WhatsApp message and check for the "Sensitive notification content hidden" case.

## Closed questions

- Does the stock desktop client keep an outgoing text that the phone never answered? No. `Device::sendPacket` writes the packet to a link and drops it when there is no link; the SMS plugin has no delivery receipt and no queue, and the desktop draws nothing at all until the phone's own row comes back. CKonnekt draws the bubble at once and keeps a queue of its own, which is a deliberate difference and is written down in S-008. [V](https://github.com/KDE/kdeconnect-kde/blob/master/core/device.cpp) [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/sms/smsplugin.cpp)

- Does the phone ever tell the other side that it did not get a text? No. The Android plugin catches everything that can go wrong while it sends a text and writes it to its own log — the code says so in a comment of its own (`// TODO: Notify other end`). A phone that cannot send a text — no permission, no service, a rejected number — looks exactly like a phone that sent it and never answered. There is no packet to ask with, so a sender cannot learn that a resend is safe. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/sms/SmsMmsUtils.kt)

- How does the phone answer a locate, and how does it stop? With sound, light and a banner titled **Found it**. On Android the find-my-phone plugin plays the ringtone on the alarm stream at full volume, flashes the torch if the user turned that on, and posts an ongoing notification titled `Found it`. That notification carries a delete intent, so swiping it away stops the sound and the torch. The plugin sends no packets back, so the Mac never hears that the phone was found; the stock desktop client says nothing either, and its DBus method is called `ring`. [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/findmyphone/FindMyPhonePlugin.kt) [V](https://github.com/KDE/kdeconnect-android/blob/master/src/main/java/org/kde/kdeconnect/plugins/findmyphone/FindMyPhoneReceiver.kt) [V](https://github.com/KDE/kdeconnect-kde/blob/master/plugins/findmyphone/findmyphoneplugin.cpp)
- Does the phone accept a connection that carries `targetDeviceId` and `targetProtocolVersion` in the plaintext identity? Yes, the phone checks the target and refuses a connection meant for another device. The desktop sends both when it opens a connection. [V]
- Which way did a text go? The `type` field, the Android SMS message type. The `event` field is a set of flags about the message, not the direction, and is only a fallback for older senders. [V]
- How is a conversation asked for? With `kdeconnect.sms.request_conversation` and a numeric `threadID`. The underscore form `thread_id` is what the phone puts in the messages, and a thread id sent as a string finds nothing. [V]
- Is the UDP identity broadcast enough on its own? No. It finds the phone, but the mDNS path is what carries the host name. Both are needed, because the phone's Bonjour registration goes stale while its broadcast does not. [V]
- Can an image be put on the Android clipboard? No. The Android clipboard plugin reads text only, so an image goes to the phone as a shared file. [V]
- Does the phone answer `kdeconnect.sftp.request` with its file server on this device? Yes. It answers with the address, the port, the user and the password, and the folders can be listed and a file pulled over SFTP. [V]
- Does the phone answer `kdeconnect.contacts.request_all_uids_timestamps`? Yes, once the phone has been given the Contacts permission and has been told, per device, that it may send its contacts to this Mac. Until then it says nothing, and the plugin is listed in its capabilities either way. [V]
- Which packet asks the phone for the cards of some contacts? `kdeconnect.contacts.request_vcards_by_uid`, in the singular. The phone's constant is named in the plural, but the string it holds is not. [V]
- Is there a packet for the phone's call log? No. The phone reports calls as they happen, and the history on the Mac is what it has seen. [V]
- What did "Password authentication" in the middle of a listing mean? It is the SSH client saying that it got in. It is not a complaint from the server. [V]
- Why did the file list look empty? The phone's server gives only the name of each file, with no path, so the path has to be made from the folder that was asked for. A folder with nothing in it gives no rows at all. [V]
- Does the phone report calls on GrapheneOS? It can, but only when the telephony plugin has both **Phone** and **Call log**. Without them the plugin never starts and no telephony packet is ever sent, although the phone still advertises the packet types. [V]
- Does GrapheneOS's Contact Scopes break the contacts plugin? No. With scopes on, the app is made to look as if it has the Contacts permission, so the plugin answers, but it sees only what the scopes allow. [V]
