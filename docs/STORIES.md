# Stories

CKonnekt. A native macOS KDE Connect client. Screens will be captured from
the reference app during the `clone` milestone and referenced here by name
once they exist.

## Product identity

The product name is `CKonnekt`, and the app-wide bundle identifier is
`com.ckonnekt.app`. The identifier is deliberately neutral: no developer name,
email address, or personal handle belongs in the bundle identifier, signing
requirement, dispatch queue, saved-state path, source fixtures, or
documentation. Device-specific values such as the paired phone's id and this
Mac's hostname may appear only in local data and protocol messages for the
devices they identify.

Renaming the app must preserve the paired phone, this Mac's device identity,
its pinned peer certificate, and the user's settings. The old application
bundle and its local data are migrated once; the new product then uses only
the CKonnekt identifiers above.

Acceptance:
- [self] The visible app name, executable, app bundle, and package targets
  all use `CKonnekt`.
- [self] The bundle identifier and ad-hoc signing requirement are
  `com.ckonnekt.app`, and the registered URL scheme is `ckonnekt`.
- [self] The SwiftData store, credentials, preferences, debug log, saved
  application state, and dispatch queue use CKonnekt identifiers.
- [unit] A one-time migration copies the former store, host identity, pinned
  peer certificate, and user preferences without changing their contents.
- [manual] After the first CKonnekt launch, the already paired phone is still
  paired and the existing settings and local data are present.
- [self] A later launch does not read from the former app's active paths.

## Milestones

1. **M1 Connect**: find the phone over the local network, pair, and see it
   on the dashboard. End to end, survives a restart.
2. **M2 Converse**: SMS threads and mirrored notifications, with reply.
3. **M3 Move**: file transfer both ways, clipboard sync, menu bar drop target.
4. **M4 Polish**: contacts, settings, icon, empty states, light and dark.

---

## M1 Connect

### S-001 Discover the phone on the local network
As the user, I open CKonnekt and the phone appears in the device list
without me typing an address.
Screens: 01-dashboard.png, 02-discover.png
Acceptance:
- [self] The browser finds a device advertising `_kdeconnect._udp` in `local.`
  and lists its id, name and type from the TXT record.
- [self] A UDP broadcast identity packet on port 1716 also discovers a device
  that does not answer mDNS.
- [manual] The phone appears in the list within two seconds of the app
  opening, with the phone on the same WiFi.
- [unit] A TXT record missing `protocol` is treated as protocol version 0 and
  does not crash the parser.
- [self] A device that is not paired is forgotten when it has not announced
  itself for five minutes. It was only a device that was on the network, and
  the list does not keep the ones that were here once.
- [self] The peer the test suite advertises is not a device and is never
  listed. The test needs the real network, because the real network is what
  the discovery path is.
- [self] The count in the menu bar is the count of the devices the list
  would show: the devices the user took out are not counted, and neither
  are the ones that have left the network.
UX:
- Flow: Open CKonnekt -> Dashboard -> Pair Another Device... -> a list of
  discovered devices -> click a device -> pairing sheet
- Surface: sidebar page, the Dashboard (a place people come back to)
- States: empty "No device paired" with a "Pair a Device" button; loading
  "Looking for devices..." with a Cancel; error "Unable to look for devices
  on this network." with a "Open Network Settings" button
- Words: "Pair a Device", "Looking for devices...", "No device paired"
- Access: the list is a standard list, arrow keys move, Return pairs,
  Escape closes the sheet
Status: done. Both paths were tested against the real phone. The mDNS
service of the phone goes stale now and then, so the UDP broadcast on 1716
is what keeps the app finding it. The test for the browser advertises from a
separate process, because mDNSResponder does not answer a record query for a
service the same client registered.

### S-002 Pair with the phone
As the user, I choose the phone and approve it, so the two devices trust each
other from then on.
Screens: 02-discover.png, 03-pairing.png
Depends: S-001
Acceptance:
- [self] The app sends a `kdeconnect.pair` packet with `pair: true` and waits
  for the phone's reply.
- [self] A reply with `pair: false` leaves the device unpaired and shows
  "Pairing was rejected on <name>".
- [self] The peer's certificate is pinned in the app's own credential folder
  on success, keyed by device id.
- [unit] A certificate whose CN does not match the claimed device id is
  rejected and the connection is aborted.
- [manual] The phone shows a pairing prompt, and accepting it pairs both
  ways.
- [snap] The list and the pairing sheet name the kind of device with an
  icon, and the words do not call a computer a phone.
- [snap] The device list is 240 points tall, so five devices are read at a
  glance without scrolling, and a longer list scrolls inside it.
- [self] A device the user took out of the list stays out: it is not
  listed again, not even after a restart, and it is not written to the
  store.
- [self] A paired device cannot be taken out of the list. It is unpaired
  first, so the trust between the two is ended on purpose.
- [self] The removed devices can be forgotten in one go, for the ones that
  are gone for good.
- [self] A removed device is forgotten once it has left the network. The
  removal is kept only while the device is still there, so it does not
  come straight back. The list of removed devices stays short, and a
  device that was here once does not haunt the panel.
- [self] The panel can search the network again. The scan starts the
  browse afresh and sends the identity packet again, so a device that was
  asleep when the app started is found without a long wait.
- [self] A link that fails is not a search that failed. The sheet never says
  that it cannot look for devices on the network while it is showing the
  devices it found, and a failed link to a paired device does not put that
  words on the screen.
- [self] The failure of a search belongs to that search. A new scan forgets
  it, and a device that is seen again proves that the search works, so the
  failure goes away on its own.
- [snap] When the search fails and nothing was found, the sheet says
  "Unable to look for devices on this network." with the reason and a
  "Scan for Devices" button. It does not send the user to the Mac's network
  settings, because those cannot find a device.
UX:
- Flow: Dashboard -> Pair Another Device... -> click a device -> pairing
  sheet shows "Waiting for approval on <name>" -> the device is accepted ->
  sheet closes -> the device appears on the Dashboard
- Surface: sheet (one short task that must finish or cancel before going on)
- States: waiting "Waiting for approval on <name>" with a Cancel button;
  rejected "Pairing was rejected on <name>" with a "Try Again" button;
  error "Unable to pair with this device." with a "Try Again" button;
  failed search "Unable to look for devices on this network." with a
  "Scan for Devices" button
- Words: "Waiting for approval on <name>", "Pairing was rejected on
  <name>", "Try Again", "Cancel", "Scan for Devices", "Scanning...",
  "Remove Unpaired Devices", "Removed (N)",
  "Show <name> Again", "Forget All Removed Devices"
- Access: Escape cancels the sheet, Cancel cancels it, VoiceOver reads
  "Waiting for approval on <name>". The row button reads "Take <name> out
  of the list".
Status: done. Tested against the real phone. The phone showed the prompt,
accepted it, and the certificate was pinned. The pinned certificate is kept
in the app's own folder under Application Support, with the folder at 0700
and the file at 0600, because the login Keychain asks for permission on
every launch when the app is signed ad hoc. The sheet now names the device
it is pairing with, because a paired peer can be a computer as well as a
phone.

A network can hold a lot of devices that are not the user's own. The list
is therefore tall enough for five devices at a glance, and a device can be
taken out of it with the button on its row. "Remove Unpaired Devices" does
the same for every unpaired device in one go, and the "Removed (N)" menu
puts them back. A device the user removed stays removed after a restart,
because it is still on the network and would otherwise come straight back.
The removed devices can also be forgotten for good, which is what a device
that is never coming back needs.

A removed device is only remembered while it is still on the network. One
that has left is forgotten, and the "Removed (N)" menu says so. The panel
searches the network when it opens, and "Scan for Devices" searches it
again on demand. The devices that are not paired come first in the list,
under their own heading, because they are the ones a phone would be paired
with; the paired ones are listed under theirs.

### S-003 See the phone on the dashboard
As the user, I open the dashboard and see whether my phone is connected.
Screens: 01-dashboard.png
Depends: S-002
Acceptance:
- [snap] The dashboard shows a device card with the device name, a connection
  state, a battery pill and a last-seen time.
- [snap] The empty state reads "No device paired" with a "Pair a Device"
  button, in light and dark mode.
- [self] The connection state reads Connected, Connecting or Offline and
  changes when the link drops.
- [manual] Unplugging the phone's WiFi flips the state to Offline within ten
  seconds.
- [snap] The card names the kind of device with an icon, and the actions on
  it do not call a computer a phone: the card reads "Use" and "Remove...", and
  a device without a ringer has no Locate action.
- [snap] The card is one row and 68 points tall: the icon, the name and its
  state, the Use action, the Locate or Reconnect action, the Remove action
  and the battery. Many devices fit on the page, and the actions keep the
  same place on every card.
- [snap] A name that is too long for the card is cut off with an ellipsis
  and is shown in full in its tooltip. It never wraps into a column of
  single letters.
- [self] The window has a minimum width of 920 points. That is the width
  at which a card still holds a name, a state, a last-seen time, two
  actions and a battery on one row.
- [snap] The Dashboard page scrolls the whole detail panel, so a long
  device list is reached by scrolling and nothing is cut off at the side.
- [self] A peer that has not said what it is yet is shown as a device and not
  as a phone, and it is not located. The kind is learned from the peer's
  announcement on the network.
UX:
- Flow: Open CKonnekt -> the Dashboard shows the device card -> the card
  reads Connected, Connecting or Offline
- Surface: inline on the Dashboard, a status card (changes one value that is
  already on screen)
- States: connected "Connected"; connecting "Connecting..." with a spinner;
  offline "Offline" with the last-seen time below it
- Words: "Connected", "Connecting...", "Offline", "Last seen just now",
  "Use", "Reconnect", "Locate", "Remove..."
- Access: the status is a text label, so VoiceOver reads it and the state is
  never conveyed by color alone
Status: done. Tested against the real phone. The card reads "Sample Phone",
"Connected", "Last seen just now" and the battery percentage, and the
accessibility tree shows the same. A paired computer shows the same card
with a computer icon and without the Locate action, because a computer has no
ringer to ring. The kind is not guessed: a peer that has not announced one
yet is shown as an unnamed device until it does, and it is not located.

The card was two rows and 148 points tall, and the Dashboard page stopped
at 560 points, so a few devices filled the whole screen. The card is now
one row of 68 points, the page takes the whole detail panel and scrolls it,
and the action column keeps its width, so the Locate and Reconnect buttons
and the battery sit in the same place on every card.

### S-004 Keep the connection alive
As the user, I leave the app running and it reconnects when the network
comes back.
Screens: 01-dashboard.png
Depends: S-002
Acceptance:
- [self] A dropped link is tried again at most three times, a second
  later, then two, then four. After that the Mac stops and waits for the
  device, instead of trying it forever.
- [self] TCP keepalive is set to 30 seconds idle, 10 second interval, 3
  probes, so a phone that vanishes is noticed in about a minute.
- [self] The paired device and its pinned certificate survive an app restart.
- [self] A device that announces itself on the network is noticed again,
  even after the Mac stopped trying it.
- [self] The Reconnect action on the device card, in the Device menu and
  in each device's menu in the menu bar item starts a try at once, gives
  back the tries that were spent, and fails with a clear answer when the
  device has no known address.
- [manual] Walking out of WiFi range and back restores the connection
  without touching the app.
UX:
- Flow: no user action, the app reconnects on its own -> the Dashboard
  status changes from Offline to Connecting to Connected; when the device
  does not come back, the card offers "Reconnect" and the user asks for it
- Surface: inline on the Dashboard, same status card as S-003
- States: offline "Offline" with "Last seen 2 minutes ago"; reconnecting
  "Connecting..."
- Words: "Reconnect", "Reconnecting...", "Last seen 2 minutes ago"
- Access: status changes announce through VoiceOver without stealing focus
Status: done, and tested with the real phone on 2026-11-29. The phone's WiFi
was turned off and the card went Offline; the WiFi was turned back on and the
card went back to Connected by itself, with nothing touched on the Mac. The
app was then quit and opened again from the Dock, and the phone came back
within a quarter of a second with its identity kept and no key to compare.
The second session on 2026-11-30 found the other half of it: the Mac held on
to a connection that was no longer there, so it never called the phone at the
address it had just been heard at. It now calls a phone it hears from, the
way the reference clients do, at the plain address the broadcast carried, and
gives up a connection that reaches an address the phone has left.
The session on 2026-12-01 found the last piece of it. A phone announces
itself with a **name**, and the Mac kept that name only as a string it could
print; it never asked the network where the name points now, so a phone whose
address had moved was only ever dialled at the address it had left. The name
is kept beside the address now, and the name is tried when the address cannot
be reached. The answer for a name that did not work is forgotten, so the next
try asks the network again. The stock desktop client resolves the SRV target
to a plain address and dials the address, preferring IPv4 and then link-local
IPv6, and the stock Android client keeps the host name in `MdnsDiscovery` and
in `NsdResolveQueue` — so a name next to an address is what the reference
clients do, and what the Mac does now.
The session on 2026-12-09 added the last behaviour of Reconnect: the press
binds the announce socket again and starts the search over, before dialling
the last known address. A socket that could send but never hear — the fault
that made a restart the only way back onto the network — is healed by the
press itself. The run is written up in `LIVE-TEST-RESULTS.md` under T-22.
The clean run came on 2026-12-18 with the fixed build: Wi-Fi was switched off
on the phone, the card went Offline and the Mac gave up after its three
tries, **Reconnect** was pressed while the phone was still off and bound the
announce socket again, then the phone rejoined the network at a new address
with a new randomized name and **Reconnect** was pressed once more. The Mac
found the phone at `Android_8BNXN77M.local`, the phone dialled in from
`192.168.1.102`, and the link was ready in a tenth of a second.

The Mac used to try a device that could not be reached for as long as the
app ran, once every half minute, for every device that had ever been seen.
That is a lot of traffic for a device that is simply gone. The Mac now
makes three tries and stops, and the way back is either the device
announcing itself on the network, which the passive discovery still
notices, or the user's own Reconnect action. The action is on the device
card, where an offline device has a Reconnect button instead of a Locate
button, in the Device menu of the app, and in each device's menu in the
menu bar item. The waiting times live in one place, `ReconnectPolicy`, with
unit tests.

The link to one phone is kept the way the phone keeps it: the connection
whose handshake finished last. Both sides open a connection when they find
each other, so there are two for a moment. Picking the wrong one makes
each side close the connection the other one is using, and the link never
settles.

### S-005 Show the phone's battery
As the user, I see how much battery my phone has without picking it up.
Screens: 01-dashboard.png
Depends: S-002
Acceptance:
- [self] A `kdeconnect.battery` packet updates the battery percent and the
  charging state on the dashboard.
- [self] A phone that says nothing about its battery keeps the level it told
  us last, because the phone reports the battery when the level changes and
  not every time the link comes up.
- [snap] The battery pill shows a filled or empty glyph and a percentage, and
  uses the charging glyph when the phone is charging.
- [unit] A battery packet with a negative charge is ignored.
UX:
- Flow: no user action, the Dashboard battery pill updates as the phone
  reports
- Surface: inline on the Dashboard, a pill inside the phone card
- States: charging shows the charging glyph and "Charging 82%"; on battery
  shows a battery glyph and "82%"; unknown shows "Battery unknown"
- Words: "Battery unknown", tooltip on the pill "Battery level of your
  phone"
- Access: the pill carries a label and a value, so VoiceOver reads "Battery
  level, 82 percent", and the charging state is a glyph plus text, not
  color
Status: done. Tested against the real phone. The packet arrives over the
live link and the card shows the percentage and the charging state. The
phone sends the battery when the level changes, and the phone's plugin sends
it when it is made, so most links that come up carry no battery at all. The
level that was reported last is therefore kept, in the app and in the store,
instead of turning into "Battery unknown" after every restart. The phone
has no packet for asking for the battery, so the level is as fresh as the
last time the phone felt a change.

---

## M2 Converse

### S-006 List SMS threads
As the user, I see my conversations in a list, newest first.
Screens: 04-messages.png
Depends: S-003
Acceptance:
- [self] The app sends `kdeconnect.sms.request_conversations` with no body and
  renders one row per thread with the contact name, last message preview and
  timestamp.
- [snap] The list shows an empty state reading "Messages will appear here
  when received".
- [snap] The page has two columns at every window the app allows: the
  thread list on the left and the conversation on the right. The two columns
  are the same width to begin with, and the line between them can be dragged,
  so the list can be made narrower or wider. A wider list shows more of the
  preview and more of a long name.
- [self] The thread list takes half of the messages page to begin with. The
  list keeps at least 260 points and the conversation at least 320, so a
  name still fits and the bubbles can still be read. The share the user
  dragged it to is kept between launches.
- [snap] Unread threads show an unread dot, and the count appears in the
  sidebar.
- [unit] Threads are ordered by their newest message date, descending.
Status: done, and tested against the real phone. The phone lists its
threads, the app keeps them newest first, and the sidebar badge counts the
unread messages. The phone's thread id is kept apart from the id the Mac
gives the thread, so the two can never be mixed up.

The phone can know one number by two ids, when the number is written in
two ways: `+12025550101` from the network and `02025550101` from the
person. The app finds the conversation by the number as well as by the id,
keeps every id the phone knows the conversation by, and puts two rows for
one number into one. The phone is asked for both of its threads, so no
message is left out. One number is one row in the list.

### S-007 Read a conversation
As the user, I open a thread and read it the way I read Messages on a Mac.
Screens: 05-conversation.png
Depends: S-006
Acceptance:
- [self] Opening a thread sends `kdeconnect.sms.request_conversation` with
  the `threadID` the phone gave, as a number.
- [snap] Messages render as blue bubbles on the right for sent and grey
  bubbles on the left for received, with timestamps.
- [snap] Consecutive messages from the same side group together, and the
  avatar appears only on the first of a group.
- [unit] A message body is truncated to three lines in the list preview and
  full in the thread.
- [unit] A picture attached to a message keeps its part id, kind, name and
  preview.
- [self] The full picture is asked for with `kdeconnect.sms.request_attachment`
  and is put back in the message when the phone sends it.
- [snap] A picture shows in its message bubble and opens at a larger size.
- [snap] The field for the next message is a rounded box with the emoji
  picker inside it at the trailing edge, and the picker stands on the same
  line as the text. The send button is a circle with an arrow in it, on that
  line too.
- [manual] Scrolling a long thread stays smooth with 500 messages.
Status: done, and tested against the real phone: 57 threads with 87 messages
show on the Messages page, with the right snippets, dates and unread dots.
Which way a message went is read from the phone's `type` field, the Android
message type. Pictures now show with their phone-provided preview first and
are replaced by the full file when it arrives. The 500-message scroll was not
measured.

### S-008 Send a text
As the user, I type and send from the Mac.
Screens: 05-conversation.png, 06-compose.png
Depends: S-007
Acceptance:
- [self] Sending posts a `kdeconnect.sms.request` with `version: 2`,
  `messageBody` and `addresses` holding one `address`.
- [self] The sent bubble appears at once, with the line under it reading
  **sending**. Only when Android reports the echoed message with type 2 in
  `kdeconnect.sms.messages` does it read **sent**. That is Android's local
  SMS-provider status, not a carrier-level recipient-delivery receipt, and
  the tooltip says so.
- [self] A text whose packet never reaches the phone reads **not sent** at
  once. A text that leaves the Mac but has no matching Android status reads
  **unknown**, because it may still deliver. It can be sent again from the
  same bubble, with a warning that this can deliver a duplicate.
- [snap] The line under a bubble carries the time and one word: **sent**,
  **sending**, **unknown**, **waiting**, **not sent**, or **draft**. The
  explanation lives in the tooltip, so a conversation can be read at a glance
  and the detail is there when it is wanted. These six words are the whole
  vocabulary, and they are written down once, in one unit test.
- [self] **Send again**, **Try again**, and **Do not send** live in the
  bubble's menu, so a conversation is not filled with buttons. Sending again
  asks first, and the question says that the phone may get the text twice.
- [self] A text that was on the wire is never sent again by the app. The
  phone may have it, and only the phone's own rows can say so. The user is
  the one who sends it again, with the same warning.
- [self] The phone's own copy of a text the Mac sent joins the bubble the Mac
  drew for it, so the conversation shows the text once. The bubble then reads
  **sent**, and its tooltip says the phone's own database holds a row with
  these words. It is not offered for sending again. A row that arrives long
  after the send, or for another conversation, stays a message of its own.
- [self] Command-Return sends, Shift-Command-Return inserts a newline.
- [unit] An empty message is not sent.
- [self] The recipient field looks up the phone's contacts as the user
  types, by name and by number, and puts the best fits first.
- [unit] When several contacts share a common surname, the contact whose
  full name matches the person using the Mac comes first.
- [self] One letter or two digits are not a search, and the list holds a
  few people, not the whole book.
- [self] The conversations the user had lately are offered when the field
  is empty, and a name that is written is looked up, so a text never goes
  to a name instead of a number.
- [snap] The compose sheet is a native Mac sheet over the conversation, with
  the recipient and a send button. The To and Message fields have a label
  of their own and are left aligned.
- [snap] The sheet writes in the same field as the conversation: a rounded
  box with the emoji picker inside it at the trailing edge, and the send
  button is the same circle with an arrow in it. The field grows with the
  text, and the picker and the send button stand on its last line. The way
  out of the sheet is the Cancel button in the trailing corner.
- [snap] The sheet keeps its size while the list of matches changes: the
  panel has room for four people from the start, what is left over stays
  empty, and a longer list is scrolled.
- [manual] A text sent from CKonnekt arrives on the phone.
Status: done, and checked with the real phone. The bubble shows at once as
**Sent from Mac**. Android's sent record changes it to **Android reported
sent** instead of adding a second bubble; a draft stays a draft, and types 4
and 6 remain in progress. Return sends, Shift-Return starts a new line, and
Command-Return sends. The bubble no longer waits forever: a packet that never
went out is called **Not sent** at once, while a text for which no matching
Android provider status arrives becomes **Android status unavailable** after
thirty seconds. The live test text reached the correct number, but the phone
did not relay a matching provider row to the Mac, which demonstrates why a
missing Android status cannot be called failure. The wording says the text
may still deliver, and **Send again** reuses the same bubble.
The bubble was made quiet on 2026-12-08, after the user saw a conversation
filled with warning triangles, paragraphs, and buttons. The line under a
bubble now carries the time and one word, the explanation sits in the
tooltip, and the actions live in the bubble's menu. Sending again asks
first, and the question says that the phone may get the text twice.
The recipient field looks up the contacts of the phone by name and by number,
needs two letters or three digits before it looks, and offers the best fits
first, so the book of a thousand contacts is never shown at once. The contact
for the person using this Mac is raised above other people with the same
surname, so searching for that surname finds the Mac user's own contact
first. The sheet
does not move while the user types: the panel of matches has its room from
the start, what is left over stays empty, and a longer list is scrolled. The
message field is the same field the conversation writes in, and it grows with
the text, the way that one grows.
A text written while the phone is away waits for it. The bubble says
**Waiting for the phone**, it can be taken out of the queue with **Do not
send**, and it goes out by itself the moment the link comes up. The live
session on 2026-11-30 found that the flush only happened when the app was
started again, because the Mac never saw the phone go from connected to
away; the link now goes down when the phone moves, and the flush happens when
the link comes up.
A text that was already on the wire when the phone went away keeps its own
state. The packet left the Mac, so the phone may have it, and the Mac never
sends such a text again on its own. The phone's own rows are the proof, and
they are the only proof there is: when the phone comes back the Mac asks for
the conversation the text went to, and a text the rows hold is confirmed and
not sent twice. A text the rows do not hold waits for the user, with the
warning that it may still send and that sending it again can deliver it
twice.
The live session on 2026-12-02 found the rule this text follows. Seven texts
were sent twice: once at 06:18 and once at 06:35. The Mac had put them back
in the queue when the phone went away, and it sent them again when the
phone's rows came back without them. That was the Mac's own invention. The
reference clients do not do it: the stock desktop client sends one
`kdeconnect.sms.request` and has no queue and no retry at all
(`plugins/sms/smsplugin.cpp`), and the stock Android client sends the message
once (`plugins/sms/SMSPlugin.kt` calls `SmsMmsUtils.sendMessage`, which calls
`Transaction.sendNewMessage(message, save = true)`) and never says that it did
not get the message.
The texts in that session were sent to the phone's **own number**, so they
arrived on the phone as incoming messages. The phone's own copy of such a text
is not a sent copy, and it can never confirm the bubble. A missing
confirmation is not a proof that the phone never had the text, so the Mac does
not send it again. Only the user does, with **Send again** and the warning
that it can deliver a duplicate.
The phone's own copy of such a text used to be shown as a second message, next
to the bubble: the text read **T-07 1417** twice, once as the Mac's own bubble
and once as a message that came in. The stock desktop client shows the text
once, because it has no bubble of its own and shows the phone's rows only.
CKonnekt keeps its bubble and now joins the phone's copy to it: the same
words, the same conversation, and the row comes back while the phone is still
answering for that text. The bubble then says **The phone has this text**, and
it is not offered for sending again, because the phone's message database
holds a row with these words. The rule is narrow on purpose: the protocol
cannot say that a row is the phone's copy of a text the Mac sent, so a row
that arrives long after the send, or for another conversation, stays a message
of its own.
The Mac asks the phone for the conversation a text went to, and asks again
while the text is on its way. A text the phone never answered is not asked for
again and again: the phone has already said everything it will say about it,
and the stock desktop client does not poll for a status at all. Such a text is
asked for once more when the phone comes back. Two texts with the same words
are told apart by their order: the phone sends its rows newest first, so the
newest row belongs to the newest attempt and the older bubble keeps waiting
for its own row.

### S-009 See mirrored notifications
As the user, I get my phone's notifications in Notification Center.
Screens: 07-notifications.png
Depends: S-003
Acceptance:
- [self] A `kdeconnect.notification` packet becomes a
  `UNNotificationRequest` carrying app name, title, text and timestamp.
- [self] The Mac asks the phone for the alerts it is showing when the link
  comes up, so the list is not empty after a restart.
- [self] A new link asks the phone again, and alerts missing from that fresh
  answer are retired instead of staying stale in the list.
- [snap] The Notifications page has a Refresh action that asks the phone for
  the alerts in its shade again.
- [self] Settings shows the current Notification Center permission and can
  ask macOS for it when it has not been decided yet.
- [self] A phone alert is presented in Notification Center even when
  CKonnekt is the active app.
- [manual] A WhatsApp message shows on the Mac within a second of arriving
  on the phone.
- [snap] The notification shows the app name as the subtitle and the body as
  the text.
- [unit] A packet with `isCancel: true` removes the notification instead of
  showing it.
- [unit] A one-time code or a password in an alert can be shown as dots, in
  Notification Center and in the app's own list. The store keeps the whole
  alert, so the code can still be copied, and one alert at a time can be
  shown in full. The hiding is off to begin with, because that is what the
  stock clients do: the phone decides what to hide, and Android keeps a code
  out of sight while the phone is locked.
- [unit] An alert that carries a conversation shows the conversation, not
  only the last message. The phone sends the messages as objects, each with
  a `sender` and a `content`.
- [unit] A group chat is named after the group, and the reply field names
  the group too.
- [unit] An alert the phone calls silent is kept in the app and shown no
  popup. The phone sends the alerts it already had when the Mac asks for
  them with that flag.
- [snap] Settings has a switch that turns the hiding of codes and passwords
  on and off. It is off by default, the way the stock clients behave.
Status: done, and tested with the real phone. The packet is read, the
notification is shown, and an
alert the phone takes away is taken off the desktop. The list in the app
keeps the same alerts, newest first. A reconnect now asks for the phone's
current shade again and retires rows the phone no longer has; the old live
store had seven such rows, and they were removed by the fresh answer. The
Notifications page also has a Refresh action. The Mac now asks for
Notification Center permission, shows that state in Settings, and shows an
alert even while the app is in front. The build on this Mac is signed with
an Apple Development identity now, and the phone's own alerts reach
Notification Center: seven of them were delivered during the day, and the
log holds no line saying that Notification Center is blocked. The secrets in
an alert can be hidden as well: a code or a password is shown as dots until
the user asks to see one alert in full. That hiding is off by default now.
The reference clients do not hide anything on the desktop: the phone decides
what to hide, and Android's "Sensitive notification content hidden" is the
system's own wording for a locked phone, not something KDE Connect sends.
The stock desktop client shows the text as it was received, and even copies a
code to the clipboard in addition to showing it. The Mac's own hiding stays
as a switch for anyone who wants it, and the copy action is unchanged.

The conversation of an alert was read as a list of plain strings, but the
phone sends a list of objects with a `sender` and a `content`. The Mac
therefore found no conversation at all: the body of a message alert was the
last message only, a code that was only in the conversation could not be
copied, and the name of a group was lost. The conversation is now read the
way both reference clients read it, and the body of the alert is the whole
conversation, the way the stock desktop client shows it.

The phone sends the alerts it already had when the Mac asks for them with
`silent: true`, and the stock desktop client shows no popup for a silent
alert. The Mac did the same only by noticing that the words had not changed.
It now follows the flag as well, so an alert that arrives with new words in
answer to a request no longer sounds a banner either.

### S-010 Reply to a notification inline
As the user, I type a reply in the notification popup and send it.
Screens: 07-notifications.png
Depends: S-009
Acceptance:
- [self] A notification carrying `requestReplyId` gets a
  `UNTextInputNotificationAction` named Reply.
- [self] Replying sends `kdeconnect.notification.reply` with the
  `requestReplyId` and the typed message.
- [manual] A reply typed in the Mac notification appears on the phone.
- [unit] A notification with no `requestReplyId` gets no reply action.
Status: done, and tested with the real phone on 2026-12-18: an SMS arrived
from an allowed number, the mirrored notification offered **Reply**, the
reply was typed and sent from the Mac notification, the log recorded
`sending kdeconnect.notification.reply`, and the phone's own message list
came back with the reply as its sent copy.

### S-011 Dismiss on the Mac, cleared on the phone
As the user, I dismiss a notification on the Mac and it disappears from the
phone too.
Screens: 07-notifications.png
Depends: S-009
Acceptance:
- [self] Taking an alert away on the Mac sends a
  `kdeconnect.notification.request` packet with `cancel` and the same id.
- [self] A `isCancel` packet from the phone removes the delivered Mac
  notification by identifier.
- [self] The alert can also be taken away from the list in the app.
- [manual] Dismissing on the Mac removes it in the phone's notification
  shade.
Status: done, and tested with the real phone on 2026-11-30. An alert arrived
on the phone, it was dismissed on the Mac, and the person at the Mac checked
the phone's shade: the alert was gone from it.

The story first said the Mac sends `kdeconnect.notification` with
`isCancel: true`. That is the other way round: the phone sets `isCancel`
when the user dismisses an alert there. The Mac asks the phone to take an
alert away with `kdeconnect.notification.request` and the `cancel` field.
Both the phone and the desktop client read it that way.

### S-012 Trigger notification actions
As the user, I tap a notification action, such as Mark as read, and it
happens on the phone.
Screens: 07-notifications.png
Depends: S-009
Acceptance:
- [self] A notification's `actions` array becomes notification actions in
  order.
- [self] Tapping one sends `kdeconnect.notification.action` with the
  notification id and the action title.
- [unit] An action list longer than three is truncated to three, with the
  rest in the notification body.
Status: done, and tested with the real phone on 2026-12-09: an alert from an
app that carries a button showed that button on the Mac, and pressing it did
what it said on the phone. The phone's own KDE Connect alert cannot be the
one, because the Android plugin never sends its own package.

### S-013 Filter noisy apps
As the user, I stop one app from reaching my Mac.
Screens: 08-settings-notifications.png
Depends: S-009
Acceptance:
- [self] A blocked app name drops its notifications before they are
  presented.
- [snap] The settings screen lists the apps seen so far with a toggle each.
- [self] The block list survives an app restart.
- [self] A switch is on when the app is allowed and off when it is blocked.
- [unit] Blocking an app does not block its notification dismissals.
Status: done. The Settings window reads the main window's store, so the tab
lists the seeded apps; tools/snap.sh captures settings-notifications-*.png.
Turning a switch off blocks the app and turning it on allows the app again.
The Mac's own Notification Center permission is shown above these switches,
so it is clear when macOS, rather than one phone app, is stopping delivery.

---

## M3 Move

### S-014 Send a file to the phone
As the user, I send a file from the Mac and it lands on the phone.
Screens: 09-files.png
Depends: S-003
Acceptance:
- [self] Sending posts a `kdeconnect.share.request` with `filename` and a
  payload, and opens a second TLS socket on a port in the payload transfer
  range.
- [self] Progress arrives through `kdeconnect.share.request.update`.
- [snap] The Files screen shows one row per transfer with the filename, a
  progress bar and a cancel button.
- [manual] A file sent from the Mac opens on the phone.
- [unit] A transfer for a file that no longer exists fails with a message
  instead of a crash.
Status: done, and tested with the real phone on 2026-11-30. The bytes travel
over a second TLS socket on a port of the protocol's range, and a test sends a
file to itself over the loopback interface and reads it back whole. The
Files page shows one row per transfer with the filename, a progress bar and
a Cancel button. Three files went to the phone during the live session, and
each one showed its progress and finished.

### S-015 Receive a file from the phone
As the user, I pull a file from the phone onto my Mac.
Screens: 09-files.png
Depends: S-014
Acceptance:
- [self] An incoming `kdeconnect.share.request` with a payload starts a
  download into a chosen folder.
- [self] The download writes to a temporary file and renames it on
  completion, so a partial file never appears as finished.
- [manual] A file shared from the phone appears in the Mac's Downloads
  folder.
- [unit] A download with no payload shows an error and no empty file.
- [unit] The bytes are fetched from the address the working link already has,
  the way the stock desktop client does, and an address the network turns
  down is tried again. The phone keeps its payload socket open for ten
  seconds, so a second try still has time to arrive.
Status: done, and tested with the real phone on 2026-12-09: two files came
over from the phone and both finished with every byte counted. The file is
written to a temporary name and renamed when the last byte arrives, so a
partial file
never looks finished. The name is made safe first, so a phone cannot write
outside the folder.

### S-016 Drop a file on the menu bar
As the user, I drag a file onto the menu bar icon and it sends to the phone.
Screens: 10-menubar.png
Depends: S-014
Acceptance:
- [manual] Dragging a file onto the menu bar icon highlights it and sends
  the file on drop.
- [manual] Dragging a folder is refused with a sentence that says folders
  are not sent, and nothing leaves the Mac.
- [self] The drop target is an `NSStatusItem` view, so it accepts drops
  where a `MenuBarExtra` would not.
- [self] The menu bar icon has a name of its own, so macOS remembers where
  the user put it and puts it back there after a restart. The app sets no
  place of its own.
- [unit] A drag of more than 50 files is refused with a message.
Status: done, and tested with the real phone on 2026-12-09: a file dropped
on the icon went to the phone, and an 80 MB file dropped on it arrived whole.
A folder is not sent: it is refused with a sentence that says so, and R-009
carries the work of sending one. The menu bar item is an
AppKit status item with a view of its own on top of it, because a SwiftUI
menu bar extra cannot take a drop. The window takes the same drop as a
fallback, so a file can always be sent to the phone. On this Mac macOS puts
a newly made status item off screen, at x = -3888, because the Hidden Bar
utility leaves a spacer 5016 points wide in the menu bar. The user drags the
icon out of the hidden part of the menu bar, and macOS remembers the choice
and keeps the icon there after a restart: measured at x = 1474, on screen.
The app does not place the icon itself.

### S-017 Copy on the Mac, paste on the phone
As the user, I copy text on the Mac and send it to the phone when I want it there.
Screens: 11-clipboard.png
Depends: S-003
Acceptance:
- [self] A copy on the Mac is kept in the Clipboard page. Automatic Mac-to-phone
  sharing is off by default and requires an explicit opt-in, so an accidental
  copy does not leave the Mac.
- [self] With automatic sharing enabled, newly copied text goes to the
  selected phone. Manual Send remains available: the Send to phone button on
  the Clipboard page, the Send button on an entry, or the menu bar.
- [self] A `kdeconnect.clipboard` packet from the phone is written to the Mac
  pasteboard.
- [self] Stock Android's explicit Send clipboard action is accepted, using
  `kdeconnect.clipboard.connect` with `content` and an epoch-millisecond
  `timestamp`. Android does not acknowledge clipboard packets, so a send is
  reported only as left this Mac.
- [snap] The Clipboard screen shows what is on the Mac clipboard, makes the
  automatic-sharing choice visible, and shows the last twenty entries with a
  Copy and a Send button on each.
- [self] The same clip is one entry. A screenshot that is copied twice, or a
  text that is written again and again, does not fill the list with copies
  of itself: the newest row of it stays and the older ones are taken away.
Status: done, and checked with the real phone. The Mac clipboard is
watched twice a second to keep the history and show what is on the clipboard.
Automatic sharing is off by default; after the user opts in, newly copied text
goes to the selected phone. The phone's explicit Send clipboard action lands
on the Mac pasteboard, and the text the phone sent is not sent straight back.
The list keeps the newest twenty entries, and it keeps one entry per thing:
a picture is compared by its bytes, because the name of the file is different
every time.

### S-018 Copy an image to the phone
As the user, I copy an image on the Mac and send it to the phone.
Screens: 11-clipboard.png
Depends: S-017
Acceptance:
- [self] An image on the pasteboard sends `kdeconnect.clipboard.file` with
  the image as payload, when the phone says it takes that packet, and only
  when the user sends it.
- [self] A phone that does not take it gets the image as a shared file
  instead, because the phone's clipboard plugin reads text only.
- [unit] A clipboard entry with no text and no image is not sent.
- [snap] The Clipboard screen shows the image with the picture on it.
- [manual] An image copied on the Mac can be pasted into a chat on the phone.
Status: done, and tested with the real phone on 2026-12-09: a picture went
both ways and arrived whole. The picture is read as a
PNG, sent over the payload socket, and kept in the Clipboard page with the
bytes, so it can be put back on the clipboard. Like text, it goes to the
phone when the user sends it.

### S-019 Send the clipboard on demand
As the user, I send the clipboard to the phone from the menu bar, right now.
Screens: 10-menubar.png
Depends: S-017
Acceptance:
- [manual] Choosing "Send Clipboard" in the phone's menu in the menu bar
  sends the current clipboard immediately.
- [self] The action is disabled with a tooltip when the pasteboard is empty
  or when the device is not connected.
- [snap] The menu bar dropdown has an item per paired device, and each of
  them has a menu of its own with the Send Clipboard action.
Status: done, and tested with the real phone on 2026-12-09: the clipboard
went both ways, text and picture. The dropdown has one
item per paired device, and each device's menu shows its battery, its
state, and the commands that act on it. A menu cannot hold a pill, so the
battery is a line of text. The dropdown itself has no snapshot:
screencapture cannot open a menu bar menu, so the menu is checked by
building it and reading its titles.

### S-020 Locate the phone
As the user, I make my phone ring, to find it in the room.
Screens: 01-dashboard.png
Depends: S-003
Acceptance:
- [self] A Locate action sends `kdeconnect.findmyphone.request`.
- [manual] The phone rings and the action shows a success state.
- [unit] A second Locate within five seconds is ignored.
- [self] A device without a ringer is not located at all: a computer has no
  Locate action, and a request aimed at one is not sent.
Status: done, and tested with the real phone on 2026-12-01: the phone rang, the
button said **Locating** while it did, and the phone's own **Found it** banner
stopped the sound when it was swiped away. The button reads Locating
for three seconds after a tap, and the policy is a value with unit tests. A
paired computer has no Locate action, because it has nothing to ring. The
phone's own banner says Found it, and dismissing it stops the sound.

---

## M4 Polish

### S-021 Browse the phone's files
As the user, I browse the phone's folders from the Mac and pull a photo.
Screens: 12-file-browser.png
Depends: S-015
Acceptance:
- [self] The app sends `kdeconnect.sftp.request` with `startBrowsing: true`
  and receives `kdeconnect.sftp` with `ip`, `port`, `user` and `password`.
- [self] The browser lists directories over SFTP with those credentials.
- [snap] The file browser shows a column of folders with a back button and a
  sidebar of common places such as DCIM and Downloads.
- [self] The places and the files share the width of the page, and the line
  between them can be dragged, so the places can be made narrower or wider.
  The places keep at least 180 points and the files at least 300.
- [snap] Both columns take the whole height of the page, so a folder with
  nothing in it does not cut the places off or leave a hole under them.
- [manual] A photo in DCIM/Camera can be pulled to the Mac.
Status: done, and tested with the real phone on 2026-12-09: the Mac read
the phone's file list and opened a file from it. The Mac asks the phone
for its file server with `kdeconnect.sftp.request`, not `kdeconnect.sftp`,
which is the packet the phone answers with. The listing and the download
were tested against a local SSH server: the password is handed over through
an askpass helper and never written down. The phone was off the network
during the test, so its own file server has not been read yet.

Then the phone's own file server was read, and it answered. The listing
has three quirks that each looked like a broken folder the first time:
the SSH client says "Password authentication" on its way in, the server
gives only the name of each file with no path in front of it, and a file's
mode can be `----------` because the phone's server has no permissions of
its own to report. The path is made from the folder that was asked for,
the chatter is not read as a complaint, and a folder with nothing in it
shows as empty rather than as an error. Fifteen folders were listed at
the root of the phone's storage, sixty-one photos in DCIM/Camera, and a
1.7 MB JPEG was pulled whole.

### S-022 Search contacts and dial
As the user, I find a contact and call them from the Mac.
Screens: 13-contacts.png
Depends: S-003
Acceptance:
- [self] The app requests contact uids and timestamps, then vCards by uid.
- [snap] The Contacts screen has a search field and a list showing names and
  numbers.
- [manual] Choosing Call places the call on the Mac, with the system's own
  phone app.
- [snap] A contact with a number has Call, Message, and Copy actions, shown
  as familiar icons with tooltips. Message uses one speech bubble because it
  starts one message.
- [self] Message opens the new-message sheet with the contact's number, and
  a sent text opens that contact's conversation.
- [unit] A contact with no number shows "No phone number" instead of a Call
  button.
Status: done. The contacts were tested with the real phone: a thousand of
them came over with the names the phone knows them by, and the
conversations took them. The protocol has no packet that places a call on
the phone: the phone's telephony plugin reports the calls that come in and
can mute its ringer, and nothing more. So Call dials on the Mac with a
`tel:` link, and Copy is the way to the number when there is no phone app.
A contact with a number also has a Message action. It opens the same new
message sheet as the Messages page, with that number already filled in, and
opens the conversation after the text is sent.

The phone's contacts did not answer at first, because the phone had not
been given the Contacts permission, or had not been told that it may send
its contacts to this Mac. The plugin is listed in the phone's capabilities
either way, so the app could not tell "not allowed" from "not there". The
Contacts page now asks for the contacts again every time it is opened, and
says where to say yes on the phone when the list is empty.

The phone runs GrapheneOS, which offers Contact Scopes instead of the
Contacts permission. With scopes on, the app is made to look as if it has
the permission, but it sees only the contacts the user shares with it. The
plugin's own permission check passes either way, so the phone answers with
whatever the scopes allow, and an empty scope list looks exactly like an
empty phone book.

The phone sends its contacts in two steps: the ids with the time each
contact last changed, and then the cards themselves. The request for the
cards is `kdeconnect.contacts.request_vcards_by_uid`, in the singular,
which the phone's own constant does not tell you. One request for every
contact answers with a packet of megabytes, so the ids are asked for in
batches of fifty, and only the contacts that changed are asked for again.
A thousand and seventy-four contacts arrived from the phone, and the
conversations took the names of the contacts they belong to.

The names came out wrong for a fifth of the contacts: the list showed
`=42=6C=C3=A5=62=C3=A4=72=73=68=75=73=65=74` where it should have
shown `Blåbärshuset`. The phone writes a name with letters outside plain
ASCII quoted-printable, with the character set named in the property, and
its cards end their lines with a carriage return and a line feed. Both are
undone now, so the list shows the names as the phone knows them, and the
conversations take them too. The contacts are asked for again when the
reader changes, so the old copies are replaced.

A long name is cut in a third way, with a `=` at the end of the line and
the rest of the value in the line under it. Read as two lines, the name
came out with its last letter half written, as `Återvinningscentral SÃ`.
That is undone too.

### S-023 Show incoming calls
As the user, I see who is calling on the Mac.
Screens: 14-call-alert.png
Depends: S-003
Acceptance:
- [self] A `kdeconnect.telephony` packet with `event: ringing` raises a
  notification with the contact name and number.
- [self] A packet with `event: missedCall` raises a different notification.
- [snap] The alert has no Accept or Decline buttons, because the protocol has
  no way to act on them.
- [unit] A `talking` event raises no notification.
- [snap] The Calls page says that its saved entries are calls observed by
  CKonnekt, not the phone's full call log, and says when a call event was
  last received in the current app session.
Status: done. Ringing and missed calls raise two different alerts, with no
Accept or Decline because the protocol has no way to answer. The end of a call
takes the ringing alert away. A live incoming test call produced the ringing
and missed-call packets, and the call was added to the Calls history at once.
The page also says when it last received a call event in the current app
session, so a saved entry from an earlier session cannot be mistaken for a
current one.

The phone sends `isCancel` as the word `"true"` and not as a boolean, so a
reader that only knows booleans never hears that a call is over. The app
reads both ways of saying yes.

The phone's telephony plugin needs two permissions, Phone and Call log,
and without them it never starts, so not one `kdeconnect.telephony`
packet is sent. The phone still advertises the packet types, so the Mac
cannot tell that the permission is missing. On the phone: Settings → Apps
→ KDE Connect → Permissions → Phone and Call log. With the Contacts
permission as well, the phone sends the name of the contact; without it,
the number itself comes as the contact name.

### S-024 Start at login
As the user, I have CKonnekt running when I sit down at the Mac.
Screens: 08-settings-general.png
Depends: S-004
Acceptance:
- [self] `SMAppService.mainApp.register()` is called from a settings toggle
  and the state is reflected in the toggle.
- [manual] After a restart the app is running and the phone reconnects.
Status: done, and tested on 2026-12-09: the app came up by itself after a
logout and a login, and the login item is registered with the system.
Settings > General has the switch, and it shows the state the system reports
rather than the state that was asked for.

### S-025 Set up the app
As the user, I control what the app does and what it looks like.
Screens: 08-settings-general.png, 08-settings-notifications.png
Depends: S-013
Acceptance:
- [snap] Settings has a General section and a Notifications section, as
  separate sidebar pages.
- [snap] Every settings panel is cards, in the Dashboard's language: the
  name of a setting is on the left in the lighter color, the value or the
  control beside it in the full ink, and the values in a card line up.
- [snap] Every card in a panel is the same width, all the way across, and a
  switch is small enough to stand on the line of text beside it.
- [unit] The name this Mac shows on the phone keeps the case the Mac shows
  it in, and a name the user writes is used as it was written.
- [snap] A toggle switches the app between light and dark appearance, and
  the change applies immediately.
- [self] Settings are stored per app and survive a restart.
- [snap] The app icon renders at 16, 32, 128, 256 and 512 pixels, with a
  distinct silhouette at 16 pixels.
Status: done. Settings uses one tab per topic, the Mac way, rather than
separate sidebar pages. Appearance has a System, Light and Dark switch that
applies at once, and the accent is kept in UserDefaults. tools/icon_review.sh
renders every look.

### S-026 Open the app from the menu bar
As the user, I open the main window from the menu bar when I want it.
Screens: 10-menubar.png
Depends: S-003
Acceptance:
- [manual] Choosing Open CKonnekt in the menu bar brings the window
  forward and focuses it.
- [snap] The app has a Dock icon and a sidebar window, unlike the menu bar
  only KDE Connect build.
- [self] The app shows no Dock icon in the background, and shows one when
  the window is open.
Status: done, and tested with the real phone on 2026-12-09. The menu bar item
and Open CKonnekt work, and the app
keeps its Dock icon while its window is open. The app no longer quits when
the last window closes: it stays in the menu bar, where the phone is still
one click away, and the Dock icon goes away with the window. The app asks
macOS for the policy rather than being an accessory app from the start, so
the Dock icon comes back the moment a window is there again. The test was
run on 2026-12-09: opening from the menu bar brings the window forward,
closing it leaves the app in the menu bar with no Dock icon, and opening it
again brings the Dock icon back.

### S-027 See the calls the phone has reported
As the user, I see the calls that came in while the app was running.
Screens: 15-calls.png
Depends: S-023
Acceptance:
- [self] A `kdeconnect.telephony` packet with `event: ringing` puts a
  ringing call in the history, and one with `event: talking` makes it
  answered.
- [self] A call that rang and was never answered ends up as a missed call.
- [self] The end of a call is matched to the active call even when the
  number is written in another format.
- [self] Only a call that ended in the current session can become a missed
  call; an old ended row is never changed by a later event.
- [self] A call left active by an app restart is retired when the app comes
  back, because the protocol cannot ask whether it is still running.
- [self] A later call with the same number gets its own row in the history.
- [snap] The Calls page lists the calls newest first, with the name or the
  number, how the call went and how long ago it was.
- [snap] The empty page says that the phone reports calls as they happen,
  and that the Telephony plugin has to be on for it to do so.
- [unit] A call with no number still shows, with the kind of call it was.
Status: done, and tested with the real phone on 2026-12-18: a call from an
allowed number rang out while the app was running, the phone sent the
ringing and missed `kdeconnect.telephony` packets, and the Calls page put
that call at the top as **Missed — just now** with **Last call event
received this session: just now**. The protocol has no
packet for the phone's call log, so the history is what the Mac has seen
the phone report, and the empty page says so rather than pretending the
phone has no calls. The page is built and its snapshots are reviewed in
light and dark. The phone's Telephony plugin has to be on for it to report
anything at all, and it has to have the Phone and Call log permissions, or
it never starts at all. The history therefore fills only as calls happen
while the app is running. Each call gets its own row, even when the same
number calls again. Phone numbers are compared by their normalized form, so
a change in spacing or country-code form does not leave a call open. A call
that was active when the app stopped is closed on the next start, and only
the ringing call that just ended can become missed; old rows in the store
stay as they were.

### S-028 Command the devices from the menu bar
As the user, I open the menu bar icon and work with any of my devices
without opening the window.
Screens: 10-menubar.png
Depends: S-019
Acceptance:
- [self] The menu is shaped like KDE Connect's: "Open CKonnekt", one item
  per paired device, and "Quit CKonnekt".
- [self] The menu of a device shows its battery, its state, and the
  commands that act on it: "Use", "Send Clipboard", "Locate", "Ping",
  "Reconnect", "Send Files…" and "SMS Messages…".
- [self] A command the device can never carry out is not in its menu. A
  computer has no ringer, so "Locate" is not in a computer's menu. A
  phone that has a ringer but is not connected keeps the command, greyed
  out, because it can work as soon as the phone is back.
- [self] Every command in a device's menu acts on that device. The device
  travels with the command, so a command cannot land on another device by
  accident.
- [self] The device the app sends new work to is marked with a check, and
  the other devices offer "Use".
- [self] A command that cannot work now is greyed out with a tooltip that
  says why: the clipboard send on a device that is not connected, and the
  locate on a phone that is not connected.
- [self] The number of discovered devices that are not paired is shown as
  a line of its own.
- [self] The self-test builds the menu and reads its titles.
Status: done. The menu is an AppKit menu rather than a SwiftUI menu bar
extra, because the icon has to take a file drop. The menu is built when it
opens, so the state it shows is the state of that moment. The commands of a
device's menu are carried by the menu item itself, and the model acts on
the device id that came with it. The menu is checked by building it in the
self-test and reading its titles, because a screenshot of an open menu bar
menu cannot be taken.

### S-029 See what the phone can do
As the user, I open a device and see what that phone can do, so I know what
to look for when a feature stays empty.
Screens: features-light.png, features-dark.png
Depends: S-003
Acceptance:
- [snap] The device card opens a Features sheet, with a row for every
  feature CKonnekt knows: Calls, Clipboard, Notifications, Text messages,
  Contacts, Files, Phone files, Remote input, Media keys, Locate the phone and
  Ping.
- [snap] Each row says what the feature does, and the phone's answer sits at
  the trailing edge: Advertised, Not advertised, or Waiting.
- [self] A phone that has not said yet is Waiting. It has not said that it
  cannot, so it is not told that it cannot.
- [self] A feature is Advertised when the phone's identity packet carries
  the packet types the feature needs, and Not advertised when it does not.
- [self] A feature the phone does not have says what to do about it: which
  plugin is missing, by the name the phone itself uses.
- [snap] The word of the state is written in the full ink and the mark beside
  it carries the color, so the color is never the only thing that says what
  the state is.
- [snap] The entry on the device card is a symbol and not a word, so the
  name of the device keeps its room. The sheet is also in the Device menu,
  with the shortcut Command-I.
UX:
- Flow: the Dashboard shows the device card -> the info symbol on the card
  opens the Features sheet -> the sheet says what the phone has, and what to
  do when it does not have it
- Surface: a sheet over the Dashboard, with the features in one card
- States: "Advertised" with a check, "Not advertised" with a warning, and
  "Waiting" before the phone has said anything
- Words: "Features", "Advertised", "Not advertised", "Waiting"
- Access: the state is a word, so VoiceOver reads it and the state is never
  conveyed by color alone
Status: done. KDE Connect can switch a plugin on the phone and CKonnekt
cannot, because the protocol has no packet that does it. So this sheet says
the half that is true: what the phone has said that it has, and what to do
when it does not.

The word is "Advertised" and not "Ready", because that is what the phone
says. The capabilities in the identity packet are the plugins the phone's
app has, whether or not the person switched one on and whether or not the
permission is given: a phone with the Telephony plugin compiled in
advertises it even when it cannot send a call. So the sheet never says a
feature works. The line under the card says that a plugin that is off, or a
permission that is missing, is on that list too, so the answer to "it stays
empty" is on the phone, where the phone's own settings are.

---

### S-030 Ping each other
As the user, I ping the phone, and the phone's ping reaches the Mac, so each
of us can tell that the other is there.

Depends: S-003
Acceptance:
- [self] The Mac takes `kdeconnect.ping` and says so in its identity packet.
- [self] A ping from the phone is shown in Notification Center with the name
  of the phone as the title and the ping's own text under it, or "Ping!" when
  the ping carried no text. Both reference clients show it this way.
- [self] The Mac can ping the phone from the Device menu and from the menu
  bar. The command is greyed out on a device that is not connected.
- [self] A ping is a notification of its own. It carries no text from any
  other packet, and nothing about it is written to the log.
- [snap] The Features sheet has a Ping row, and it says Advertised when the
  phone takes a ping and sends one.
- [manual] The phone's Send ping shows up on the Mac, and the Mac's Ping
  makes the phone show its own ping.
Status: done, and tested with the real phone on 2026-11-30. The Mac claimed it
could send a ping before and never did, so the phone's Send ping went nowhere.
The packet is one line, and the two reference clients are the model for what it
looks like when it arrives. On the phone, the ping has to be sent from the
page of the device it is meant for: the phone's own page for the Mac showed
its own ping notification, the Mac's page sent the packet.

---

## Post-M4 roadmap

The work below is ordered by usefulness and by how much it depends on the
protocol work already in the app. It assumes the free, stock KDE Connect
Android app; no Android fork or custom phone build is part of this roadmap.

### R-001 Finish and live-test the phone's remote controls
As the user, I control the Mac from my phone, so I can present, type, and
change what is playing without touching the Mac.
Depends: S-003
Acceptance:
- [self] The Mac advertises `kdeconnect.mousepad.request`,
  `kdeconnect.presenter`, and `kdeconnect.mpris.request` as incoming, and
  `kdeconnect.mousepad.keyboardstate` and `kdeconnect.mpris` as outgoing.
- [self] Remote-control packets are accepted only from the paired phone.
- [manual] Relative and absolute pointer movement, left, double, middle, and
  right clicks, drag, release, and scrolling work on the Mac.
- [manual] Typed text, modifier combinations, and KDE's special-key numbers
  work in the focused Mac application.
- [manual] The presentation pointer follows the phone, stays above ordinary
  windows without taking focus, and disappears when the phone stops it.
- [manual] The presenter buttons for previous, next, fullscreen, escape, and
  zoom work through the remote keyboard protocol.
- [manual] The stock Presenter's Fullscreen action, which sends KDE's F5
  code, starts or controls the focused macOS presentation with the native
  Option-Command-P shortcut instead.
- [manual] Play, pause, play/pause, next, and previous control the Mac's
  current media player.
- [snap] Settings explains the Accessibility requirement and shows whether
  CKonnekt is allowed to control the pointer, keyboard, and media keys.
- [unit] Packet parsing, special-key mapping, capability direction, and media
  response packets are covered.
- [self] The in-app self-test exercises the remote-control protocol on a
  fresh store.
- [manual] The pointer, keyboard, presenter, and media controls are tested
  against the real phone.
Status: done, and tested with the real phone on 2026-12-09. The protocol
  models, macOS event bridges, paired-device guard, Accessibility setting,
  unit tests, and self-test are in place and pass, and the pointer, the
  keyboard, the presenter and the media keys were all driven from the Mac.

### R-002 Make phone features reliable with several paired phones
As the user, I can share the clipboard, send texts, mirror notifications, and
manage several stock KDE Connect phones without mixing up their data.
Acceptance:
- [self] An incoming-call alert can send `kdeconnect.telephony.request_mute`.
- [self] A likely verification code can be copied from the alert, with an
  explicit opt-in for automatic copying.
- [self] Notification suppression can run for 30 minutes, one hour, two
  hours, or until the user turns it off; alerts are still recorded.
- [self] The phone's notification icon is attached to the macOS notification.
- [self] Automatic Mac-to-phone clipboard sharing is off by default and
  requires an explicit opt-in. Phone-to-Mac sharing works with stock
  Android's explicit Send clipboard action. A connect packet's timestamp is
  compared only with earlier timestamps from that phone, never with the Mac
  clock.
- [self] New clipboard sends and file transfers use the selected phone, while
  replies in a conversation stay with the phone that supplied it. A retry
  keeps the phone used by the original attempt.
- [self] Every clipboard, message, notification, call, file, and setting keeps
  the identity of its owning phone when shown in an aggregated view.
- [self] Removing one phone leaves the other phones, their certificates, and
  their conversations intact.
- [self] Another phone can be paired while one is already paired, without
  disturbing the phone that is already trusted.
- [self] Opening Messages, Calls, or Notifications clears that page's unread
  badge and leaves the other pages' badges unchanged.
- [self] The message composers can open macOS's native Emoji & Symbols picker
  without losing the draft or sending the message.
- [self] Text delivery distinguishes a packet that left the Mac from an
  Android provider status. The bubble keeps the ladder **sending**,
  **sent**, **unknown**, **not sent**, and **waiting**, and the tooltip
  explains which fact each one stands for. Only a matching Android
  provider record can update a Mac attempt: drafts stay drafts, types 4 and 6
  remain in progress, and type 5 fails. An unavailable status is not called
  failure. **Send again** is reserved for attempts that may still deliver;
  known failures use **Try again**. A retry reuses the same bubble, and a
  provider record that cannot be assigned to either attempt is left
  unconfirmed instead of being guessed as sent.
- [snap] The bubble shows the delivery state in one word under the text, next
  to the time: **sent**, **sending**, **unknown**, **waiting**, **not sent**,
  or **draft**. The full wording is in the tooltip, and the actions are in the
  bubble's menu.
- [self] A text written while the phone is away waits for it. The bubble
  says **waiting**, it survives a restart of the app, it goes
  out by itself when the link comes back, and **Do not send** takes it out
  of the queue.
- [self] The Mac asks the phone for the conversation a text went to, and
  asks again while the text is on its way, so the phone's own copy of the
  text can confirm the bubble.
- [self] When the link comes back, the Mac asks the phone for every
  conversation that holds a text still waiting, and it asks again every ten
  seconds for as long as the conversation the user has open holds one. A text
  that was sent earlier is only in the answer to a question about its own
  conversation, so this is what lets it find its confirmation.
- [unit] The mute request has the protocol type and an empty body; code
  detection follows KDE Connect's four-to-ten-digit rule; suppression
  precedence and timing, payload hashes, icon-cache integrity, exact device
  ownership, delivery states, and retry routing are covered.
- [snap] Dashboard, Calls, Clipboard, Messages, Notifications, and Settings
  show the new actions, provenance, controls, and diagnostics in light and dark
  mode.
- [snap] At the smallest window the app allows, 920 by 480, the sidebar keeps
  its full width, the device card keeps its name, its state and its actions
  on one row, and the Messages and Phone Files pages keep their two columns
  side by side, so no text is cut off and no page runs past the window.
- [self] Settings > Build shows the app version, and in a development build
  the source commit, the build number, the configuration and the build time.
  A release build shows the version only.
- [self] The Dashboard shows the live runtime state of the phone, clipboard,
  messages, and notifications.
- [self] The in-app self-test exercises automatic and explicit code copying,
  quiet-mode recording, notification actions, icon attachment, delivery
  retries, and multi-phone routing on a fresh store.
Status: done, and tested with one phone. The protocol models, payload
transfer, persistent icon
cache, macOS notification actions, app controls, exact multi-phone ownership,
delivery states, retries, diagnostics, unit tests, self-test, and snapshots are
in place and pass. On the available stock Android phone, Mac-to-phone and
phone-to-Mac clipboard transfer and one text delivery have been checked
successfully; no further text is sent without explicit approval. Notification
Center delivery is proven on the signed build. Live muting and icon delivery
were checked on 2026-11-30: the phone went quiet when the Mac asked, and the
app icons of the alerts now arrive. Only one stock Android phone has been
available, so the several-phone side of this story is proven by the unit
tests and the self-test rather than by two phones at once.

The phone says nothing about a text it was asked to send, and the text in the
phone's own message list is the only proof that it went out. The Mac never
asked for that list, so every text it sent ended as **Android status
unavailable** even when the phone had sent it. The Mac now asks for the
conversation the text went to, and asks again while the text is on its way.

A text written while the phone was away used to be lost. It now waits for the
phone, says so, and goes out by itself when the link comes back. The stock
desktop client drops such a text, so this is the one place where CKonnekt is
more careful than the reference.

### R-003 Stream large file transfers
As the user, I send a large file without the Mac having to hold the whole
file in memory.
Acceptance:
- [self] The outgoing payload socket reads bounded chunks from the file on
  disk instead of first building one `Data` value.
- [self] Progress still reaches the Files page and a failed transfer still
  has a useful error.
- [manual] A file larger than the old in-memory limit reaches the phone.
Status: done. The outgoing transfer
reads the file from the disk in 256 kB pieces as it goes out, so only one
piece is ever in memory. The size the phone is told comes from the file
itself, and the file is opened before the listener is made, so a file that
cannot be read is reported at once. A file that turns out to be shorter than
the size that was announced fails the transfer instead of leaving the phone
waiting for bytes that never come. Two tests cover the path over the real
socket: a file on disk comes back whole, and a short file fails cleanly. The
live test on 2026-12-09 sent an 80 MB disk image from the Mac to the phone in
256 kB pieces, and every byte of it arrived.

### R-009 Send a folder of files in one drop
As the user, I drop a folder and its files go to the phone, so a folder of
photos does not have to be picked file by file.
Acceptance:
- [manual] Dropping a folder sends the files inside it, and says how many.
- [self] The 50-file limit holds across a whole drop, not across each folder
  in it.
Status: not started. Deferred out of 1.0 on purpose: a folder says nothing
about the shape it had, hidden files have to be left out, and the limit has
to be counted across the whole drop. 1.0 refuses a folder with a sentence
that says folders are not sent, so nothing is half-sent and nothing is
silent.

### R-004 Show and control Android media from the Mac
As the user, I see what is playing on the phone and control it from the Mac.
Acceptance:
- [self] The Mac asks the phone for its media-player list and now-playing
  state with `kdeconnect.mpris.request`.
- [self] The phone's `kdeconnect.mpris` replies are shown with player, title,
  artist, album, playback state, and position when available.
- [self] Play, pause, next, previous, seek, and volume requests use the
  stock Android media-session plugin.
- [self] A compact player is available in the menu bar.
- [manual] Media playing on the phone appears on the Mac and the Mac's
  controls change the phone's media session.

### R-005 Send links and text to the phone
As the user, I send a link or a piece of text to the phone, from the app or
straight from the browser.
Acceptance:
- [self] `kdeconnect.share.request` can carry a URL or plain text and opens
  in the stock Android share plugin.
- [self] The app has a native Send Link action.
- [self] A registered `ckonnekt` URL scheme can receive a link.
- [manual] A URL sent from the Mac opens on the phone.
- [manual] A Safari or Chrome share target can send the current URL.

### R-006 Improve dual-SIM messages and the phone file browser
As the user, I choose the SIM for a text and can find, preview, and pull
files from the phone more easily.
Acceptance:
- [self] The SMS composer can choose a SIM when the phone reports usable
  subscription ids.
- [self] Image previews can be pulled temporarily and shown in the browser.
- [self] A folder can be downloaded recursively with bounded concurrency.
- [manual] A phone photo can be previewed and a folder can be pulled to the
  Mac.

### R-007 Expose the remaining KDE desktop controls
As the user, I can run a small safe set of commands, change the Mac's system
volume, and receive Mac notifications on the phone.
Acceptance:
- [self] A safe allowlist can lock the screen, sleep the Mac, restart it, or
  take a screenshot; arbitrary shell commands are not exposed.
- [self] Mac system volume can be read and changed over
  `kdeconnect.systemvolume.request` and `kdeconnect.systemvolume`.
- [self] The Mac can send `kdeconnect.notification` to the stock Android
  Receive Notifications plugin.
- [manual] Each enabled control works with the real phone.

### R-008 Test the conditional phone features before promising them
As the user, I get useful call and dial actions only when the stock Android
app exposes them reliably.
Acceptance:
- [manual] Check whether a WhatsApp call's notification packet contains
  non-activity Answer and Decline actions.
- [manual] Capture a Signal voice call and an ordinary cellular call, and
  check whether their packets can be tied together by a stable originating-app
  identifier or call id.
- [self] A call is labeled as coming from an app only when the protocol
  proves that origin; a timed notification match is not presented as proof.
- [manual] Check whether a `tel:` link sent to the phone opens a prefilled
  Android dialer.
- [self] Only behavior that works reliably is presented as a feature.

Status: in progress. TODO: identifying a Signal call remains unresolved. The
stock telephony packet carries neither an originating-app id nor a call id,
so CKonnekt must not present a timed notification match as proof that a call
came from Signal. Revisit this only if a stock protocol extension supplies
that evidence.

### R-010 Celebrate the seasons
As the user, I see the app dress for Christmas, New Year's Eve, Easter and
Midsummer on their local dates, and I can turn all of it off in one place.
Depends: S-025
Acceptance:
- [unit] The season comes from the Mac's local Gregorian calendar: Christmas
  Dec 1 – Jan 6, New Year's Eve Dec 31 – Jan 1 (over Christmas), Easter from
  Good Friday to Easter Monday by the computus rule, Midsummer from Midsummer
  Eve to Midsummer Day. The clock is injected, and the year boundaries are
  tested.
- [self] One switch in Settings > Appearance turns every seasonal surface on
  or off at once, and the choice is kept.
- [self] The menu bar icon keeps its template rendering with the seasonal
  mark, the Dock icon is composed in memory only, and turning the season off
  restores the standard icons.
- [self] On New Year's Day the firework blooms once, on the first Dashboard
  draw after midnight, and the quiet greeting lasts until noon.
- [self] The Easter egg hunt has four hidden eggs, each recorded once, kept
  per year, and hidden with the decorations.
- [snap] Every theme renders in light and dark, and Reduce Motion freezes the
  garland, the firework and the egg wiggle.
- [self] No seasonal surface touches the protocol, the store or the phone.

Status: done. The seasonal rules live in `CKonnektKit/Seasonal`, the drawing
in `Sources/CKonnekt/Seasonal`, and `APP_SEASON` forces a theme for
snapshots and tests the way `APP_ACCENT` does. Deliberate differences from
the proposal mock, which was drawn for a generic window: CKonnekt has no
page-head Connected pill, so the lavender egg hangs beside the device card's
Connected pill in the card's own leading padding, taking no part in the
row's layout; the mint egg stays inside the card's bottom-trailing corner
instead of hanging below the card, so it never covers the next card; the
empty-state egg hangs on the right side, halfway down, as the mock does; and
the garland hangs over the Dashboard as an overlay pinned to the top, not in
flow as the mock draws it, so a season never rearranges the page — the New
Year greeting therefore lives in the sidebar footer beside the version
label, where the Easter completion message is, keeping the top band purely
decorative.

---

## Dropped

- Accounts, sign in, cloud sync
- Sharing the app with other users
- Analytics or telemetry reporting
- Upgrade prompts or in-app purchase
- Analytics of the phone's battery health, only the percentage is shown
- A full Chrome or Safari extension beyond the share target in R-005

## Requires an Android fork or a protocol extension

These are not promised as features of the stock Android app:

- Answering or declining ordinary cellular calls, including WhatsApp calls,
  because the stock protocol has no call-answer packet
- Routing call audio to the Mac
- Reliably identifying the app that originated a call, including Signal; the
  stock telephony packet carries no originating-app id or call id
- Reading the phone's full historical call log; the app shows calls observed
  while it is running
- Wallpaper synchronization
- Automatic Android-to-Mac clipboard reading on Android 10 and later; the
  user must use KDE Connect's Send Clipboard action
- Images on the Android clipboard; the stock clipboard plugin carries text
- Interoperable transfer resume, because the protocol has no resume token
- Battery-health, storage-capacity, or other hardware telemetry

## Later

- Finder Services entry, "Send to phone"
- A CLI, `ckonnekt-cli`, for scripting
- iCloud sync between two Macs
