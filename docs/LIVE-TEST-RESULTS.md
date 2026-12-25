# The live phone test — results

The session ran on 2026-11-29, on the Mac with the signed build
(`Apple Development: tomas@designpending.com (X7F7GEMPRM)`, team `X9LKHGXK33`).

## Before the session

Read from the app itself, not from a guess:

- The app was running and signed, so Notification Center delivery is possible.
  The Dashboard's Runtime status said **Alerts can be delivered to Notification
  Center.**
- Two devices were paired: **Liberty X** (the phone) and **Vostok-CachyOS**
  (a desktop, offline for 13 hours).
- Liberty X was **Connected**, **Selected**, **Last seen just now**, battery
  **78 %**.
- The phone answered on 192.168.1.175:1716, on the same subnet as the Mac
  (192.168.1.212).
- The clipboard was on **Manual Send**; automatic sharing was off.

## The results

Each test is one line: what was done, and what the app did.

### T-01 The link comes back on its own (S-004) — pass

WiFi was turned off on the phone. The Dashboard card read **Offline** at
08:13:55, read from the app's own text, not from a picture. WiFi was turned
back on, and the card read **Connected** at 08:16:00 with nothing touched on
the Mac. The phone came back with a new address, 192.168.1.122, and the app
followed it.

### T-02 The Mac survives a restart (S-004) — pass

The app was quit at 08:17:52 and opened again from the Dock at 08:17:53.
Within 220 milliseconds it had the phone's identity back, and it kept it:

    link 62f466ed29d5434a87b6717cdcb25bf7 out@192.168.1.122 state: handshaking
    handshake done for 62f466ed29d5434a87b6717cdcb25bf7 as server
    identity for 62f466ed29d5434a87b6717cdcb25bf7: kept out@192.168.1.122 closing none
    link 62f466ed29d5434a87b6717cdcb25bf7 out@192.168.1.122 state: ready

No key to compare, no pairing prompt. The Dashboard read **Connected** and
**Last seen just now** again.

### T-03 An alert arrives (S-009, S-010) — pass, after a bug was fixed

The first attempt failed, and the reason was worth finding.

**What went wrong.** The phone answered the Mac's half-minute request for its
shade with the same alert it had already sent. The Mac took the alert down and
put it back as a new one every time, so the alert arrived over and over:

    10:03:02.654  Delivering … to [.alert .lockScreen .notificationCenter]
    10:03:02.654  Presenting … as banner (["badge","sound","alert"])
    10:03:32.769  Delivering … as banner
    10:03:57.410  Presenting … as banner
    10:06:01.967  removeDeliveredAndDisplayedNotifications

Every half minute the banner sounded again, and the alert's read state and its
revealed secret went back to what they were before. The same churn deleted the
alert from the store and wrote it again, so the app's own list could not settle
either.

**The fix** (`6fd7bc2`): an alert the phone repeats is recorded but not shown
again; a refresh retires an alert only after the phone has missed it in two
answers in a row; and the row is no longer deleted and written again, so what
the user has read or revealed survives the poll.

**What happened after the fix.**

    10:41:31.557  packet from 62f466ed…: kdeconnect.notification
    10:41:31.793  delivered notifications: … [Carina Olsson]
    10:43:02.432  sending kdeconnect.notification.reply
    10:43:03.594  delivered notifications: … [Me]

The alert arrived once, was delivered once, and the reply typed into the
Notification Center went out as `kdeconnect.notification.reply`. The phone
answered with the conversation updated, and the Mac showed the reply because
the words had changed. The person at the Mac confirmed the reply arrived on
the phone.

macOS's own log agrees: two banners in the whole run, the alert and the
reply, and no `removeDeliveredAndDisplayedNotifications` in between. The
Notification Center entry was left alone instead of being torn down every
half minute.

### Notification Center delivery, proven on the signed build

The one thing T-03 could not settle was whether the alert reaches
Notification Center at all: the build on this Mac was signed ad hoc, and
macOS turns such a build away. The build is signed with an Apple Development
identity now, and the phone kept sending its own alerts during the rest of
the day. Every one of them was delivered:

    17:37:04.034  delivered notifications: … [Paprika Friberg]
    18:34:02.686  delivered notifications: … [Device is up-to-date]
    19:53:19.291  delivered notifications: … [Device is up-to-date], … [Apps are up-to-date]
    21:22:09.640  delivered notifications: … [Ledger]
    21:28:29.780  delivered notifications: … [Action required in Play Store]
    21:35:38.193  delivered notifications: … [Checking for updates]
    22:06:53.578  delivered notifications: … [Action required in Play Store], … [Nirvati]

The line lists what macOS says is on screen, and it is read from the
system, not from the app's own bookkeeping. The live log holds **no** line
that says Notification Center is blocked; the two hundred and thirty-three
such lines are all in the older log file, from the time the app was replaced
and the signature went with it.

One thing did not arrive: the icon of the Telegram alert at 22:06. The Mac
tried to fetch it over the phone's file server, and the phone's address had
moved on:

    22:06:53.572  the notification icon did not arrive: … No route to host …

The alert itself was delivered. The icon is a picture that comes with a
second connection, and that connection went to an address the phone no
longer had.

### The app was taking the CPU — found, measured, and fixed

The person at the Mac noticed the app using around ninety per cent of a
processor and asked whether it was only during the tests. It was not only
during the tests, and the cause was not the tests.

**The measurement.** The app was left alone with the phone connected, and
the CPU time was read from the process itself:

    before the fix:  10.70 seconds of CPU in 120 seconds   (9 % of one core)
    after the fix:    0.04 seconds of CPU in 120 seconds   (0.03 %)

**Where the time went.** A sample of the running process (`sample 6`)
showed the main thread idle, ninety-nine per cent of the time in
`mach_msg`, waiting for a message. The heat was in two threads, and both
were in the same call:

    2576  GetaddrinfoResolver.resolveBlocking(host:port:)
          getaddrinfo → mdns_addrinfo → _mdns_search_ex → kevent
    2138  ConnectionManager.connect(to:)
          LinkProvider.connect(host:port:deviceId:)
            → HostResolver.candidates(for:) → getaddrinfo → mdns_addrinfo

Two separate name lookups, each of them a multicast DNS query, and a name
the network does not know takes five seconds to say so. The name was
`Vostok-CachyOS.local`, the desktop that had been offline for hours. The
Mac asked the network for the name, and then asked the socket library for
the same name, and did that for each of the three tries in a burst: six
lookups, thirty seconds of waiting, for a device that was not there.

**The bigger cost.** The link to the phone was replaced every thirty
seconds, and every replacement asked the phone for all of its
conversations. The phone answers that with one packet per conversation, so
each replacement was a hundred and twenty packets, and each packet used to
be written to the store on its own.

The reason for the replacements was in the log:

    20:25:05.211  announced tiMac on the network at port 1716
    20:25:05.302  link 62f466… in@::ffff:192.168.1.103 state: handshaking

Ninety-one milliseconds after the Mac announced itself, the phone opened a
connection to it. The Mac announced itself every thirty seconds, so the
phone opened a connection every thirty seconds.

**The fix** (`03b830a`). The announcement is now quiet while a phone is
connected, which is what the stock clients do: `kdeconnect-kde` announces
itself when it starts and when the network changes, and not on a clock
(`LanLinkProvider::broadcastUdpDiscoveryPacket` is called from `start()` and
from `debouncedOnNetworkChange()`, and nowhere else). The conversations
that do arrive are put in the store in one go, with one write, instead of
one write per packet. A name is looked up once, the answer is kept for a
moment, and the socket is given the addresses instead of the name, so a
phone that is gone costs one lookup instead of six.

**What it looks like now.** The app announces itself once, at start, and the
phone connects in ninety-one milliseconds later. The link then stays up:

    20:25:05.211  announced tiMac on the network at port 1716
    20:25:05.333  link 62f466… in@::ffff:192.168.1.103 state: ready
    20:25:35.212  the identity is not announced: a phone is connected
    20:26:05.214  the identity is not announced: a phone is connected
    …

and the burst of tries against the desktop that is not there now costs five
seconds instead of thirty:

    20:25:10.229  failure(transport("The name Vostok-CachyOS.local is not known to the network."))
    20:25:11.309  failure(transport("The name Vostok-CachyOS.local is not known to the network."))
    20:25:13.316  failure(transport("The name Vostok-CachyOS.local is not known to the network."))
    20:25:22.286  stopped trying e5770388…: it is offline, and the Mac waits for it

### "Android status unavailable" — where those texts really went

Six texts were written on the Mac on 2026-11-29. Five of them ended as
**Android status unavailable**, which says that the phone never reported a
status for them. The person at the Mac asked for a way to see whether a text
that was sent while the phone was away went out at all.

**The phone's own copy is the only proof, so the Mac now asks for it.** The
phone answers a request for a conversation with every message in it, and the
text the Mac sent is among them. The Mac asks three times: right after it
sends, again while the text is on its way, and again when the link comes
back. It also asks every ten seconds while a text in the conversation the user
has open is on its way. A text the phone never answered is not asked for again
and again: another question about the same conversation cannot answer it,
because the phone has already said everything it will say about it. Such a
text is asked for once more when the phone comes back. The stock desktop client
does not poll for a status at all; it re-fetches the pending items when the
phone reconnects.

**What the phone actually had.** The Mac asked for the two conversations that
held the waiting texts and counted what came back. The counts are in the log,
and the texts themselves are not:

    21:31:19.841  the phone sent 49 texts, 20 of them its own sent copies
    21:31:20.135  the phone sent 42 texts, 19 of them its own sent copies

The Mac's own conversation holds 55 texts: 29 that came in, 20 that the
phone sent on its own, and 6 that the Mac sent. The phone's copy of that
conversation holds 49: the 29 that came in and 20 of its own. **The texts
the Mac sent are not among them.** One of the six is there — the phone's
provider record 471 confirms it, and the bubble says **Android reported
sent** — but the other five left no trace on the phone at all.

Not one of the phone's own sent copies was a text the Mac had waiting for the
same text. That was checked on every one of them, and the check is in the
code: a sent text from the phone that has the same text as a bubble that is
still waiting is written to the log. The log was empty. So the match did not
go wrong: **the phone never sent those five texts.**

**Why the phone says nothing.** The stock Android client catches everything
that can go wrong while it sends a text and writes it to its own log. The
other side is never told: the code says so in a comment of its own
(`// TODO: Notify other end`). A phone that cannot send a text — no
permission, no service, a rejected number — looks exactly like a phone that
sent it and never answered. There is no packet in the protocol that says
"this did not go out", so no Mac can tell the two apart.

**What the Mac can say.** "Android status unavailable" is honest: the phone
reported nothing. It does not claim the text failed, because the text may
still send, and the bubble offers **Send again** for that reason. What is
new is that the Mac asks the phone for the answer instead of waiting for the
phone to volunteer it, so a text the phone *did* send is confirmed and says
**Android reported sent**.

The texts that were written while the phone was away are a separate case, and
they are now kept: the bubble says **Waiting for the phone**, it goes out by
itself when the link comes back, and **Do not send** takes it out of the
queue.

## The second session — 2026-11-30, the phone in hand

The phone was picked up and the tests were run one after another. Four of them
passed. Two could not be judged, and one is blocked by the phone itself.

### T-21 A ping reaches the other side — pass, both ways

The Mac pinged the phone at 07:00:43, and the phone showed its own ping
notification with the Mac's name on it. The other way took one more try: the
ping has to be sent from the phone's page for the Mac, not from another
device's page. Done that way, the phone's ping arrived at 07:35:18:

    07:35:18.304  packet from 62f466ed…: kdeconnect.ping
    07:35:18.306  the phone pinged the Mac

### T-09 A file goes to the phone — pass

Three files went over, 4 987 bytes twice and 459 160 bytes once. Each one
showed its progress and finished:

    09:54:13.240  event: transferProgress(…, 4987/4987)
    09:54:13.249  event: transferFinished(…, ok: true)
    09:55:29.996  event: transferFinished(…, ok: true)

### T-13 The ringer is muted — pass

The phone rang, the Mac showed the call, and the **Mute** button in the
notification silenced it:

    09:56:16.021  packet from 62f466ed…: kdeconnect.telephony
    09:56:21.946  sending kdeconnect.telephony.request_mute
    09:56:21.947  asked Liberty X to mute its ringer

### The app icons of the alerts now arrive — the fix works on the phone

The fetch that used to fail with "No route to host" now works. The Mac took
the icon out of the phone three times during the session, each time within a
few hundredths of a second after the alert:

    07:22:58.795  event: notificationIcon(…, 0|com.android.messaging|0|…, b9f51d66…)
    07:28:13.578  event: notificationIcon(…, 0|app.grapheneos.apps|2|null|…, 305c97c2…)
    09:56:24.260  event: notificationIcon(…, 0|com.android.server.telecom|1|…, 6d1c437b…)

The Mac now asks the phone for the picture by the address the working link
already has, and tries again while the phone is still waiting for the bytes.
Four failures in one day, all of them within a fifth of a second, became none.

### T-04 A secret stays hidden — the phone hides it before the Mac sees it

The code was sent to the phone twice, once with the phone unlocked and once
from another device. The phone's own shade showed the code:

    Messaging — Carina Olsson — Your verification code is 481529

The Mac got Android's own wording instead:

    Sensitive notification content hidden

**This is the phone, not the Mac.** Android hides the text of a sensitive
notification from other apps that listen for notifications. The setting is in
the platform itself: `redactSensitiveNotificationsFromUntrustedListeners()` in
`NotificationManagerService`, and the wording is the platform string
`redacted_notification_message`. The stock desktop client is an ordinary app
as well, so it gets the same redacted text. Nothing the Mac does can bring
the code back.

So the Mac's own masking — the dots, **Show Content** and **Copy Code** — could
not be judged with an alert from the phone's messaging app. It needs an alert
from an app that does not hide its content. The switch itself is covered by
the unit tests and by the self-test.

### T-07 A text goes out and comes back — the text arrives, the status does not

The text **Text from the Mac 0833** was written in the Mac's Messages page and
the bubble said **Sent from Mac** at once. The phone received it. The status
never came, so the bubble ended as **Android status unavailable**.

There are two reasons, and both are on the phone.

**The test was sent to the phone's own number.** The phone's provider records
a message that arrives over the network as an *incoming* message, so its own
copy of the text is not a sent copy and can never confirm the bubble. A text
sent to somebody else is a different case, and is the one that shows
**Android reported sent**.

**Android does not tell the other side.** The stock Android client catches
everything that can go wrong while it sends a text and writes it to its own
log. The other side is never told: the code says so in a comment of its own
(`// TODO: Notify other end`). A phone that cannot send a text — no
permission, no service, a rejected number — looks exactly like a phone that
sent it and never answered.

The Mac asked for the answer anyway: every ten seconds for as long as the
conversation holds a text that is still waiting. The phone answered every
time, with the texts it had. The text the Mac sent was not among them.

### The Messages page could fall behind the phone

The text that came in during the session showed up in the Mac's Messages page
only after the app was started again.

**Why.** The phone pushes a new text when its own text database changes, but
only after the other side has asked for messages at least once since the
phone's plugin was made. When the phone's app was started again, that flag was
cleared and the phone dropped the next text instead of pushing it. Nothing
about the link changed, so the Mac had no reason to ask again.

**What the Mac does.** It asks for the conversations when the link comes up
and when the Messages page is opened, the same as the stock desktop client.
Switching to another page and back asks again. The app does not have to be
started again.

### T-05 A notification is dismissed on both sides — pass

An alert arrived on the phone, it was dismissed on the Mac, and the person at
the Mac checked the phone's shade: the alert was gone from it. The Mac sends
the dismissal as `kdeconnect.notification.request` with the alert's id in the
`cancel` field, which is what the phone reads to take the alert down.

The log cannot show the body of that packet — the body of a packet is never
written to the log — so the evidence for this test is the phone's own shade,
not the log.

### T-08 A text that never leaves — failed, and the bug it found

This one found a real bug, and the bug was worth more than the test.

**What was done.** The phone's WiFi was turned off, a text was written on the
Mac, and the bubble said **Waiting for the phone** at once, with **Do not
send** offered next to it. That part was right. The WiFi was turned back on,
and the text never went out. The bubble stayed **Waiting for the phone** until
the app was started again, and then it went out twice — once for each of the
two texts that had been waiting.

**Why the Mac did not reach the phone.** The phone came back on a new
address. The Mac heard it there and did nothing:

    11:23:21  udp identity from 62f466ed… at 192.168.1.137
    11:23:21  found 62f466ed… Liberty X at 192.168.1.137:1716

There is no connect after that line. Three things stood in the way.

1. **The Mac held on to the old connection.** The link to the phone was still
   "ready" in the Mac's own records, even though the phone had left the
   network. The rule was: a phone is called when the address it was heard at
   is not the address that is known — and only when there is no connection at
   all. A stale connection therefore stopped the Mac from ever calling the
   phone again.
2. **The Mac was quiet on the network.** The announcement the phone needs to
   find the Mac was sent only when *no* phone was connected. The other paired
   device, the desktop Vostok-CachyOS, was connected, so the Mac stayed
   quiet — and the phone, which had just come back, never heard of it:

       11:23:43  the identity is not announced: a phone is connected
       11:24:13  the identity is not announced: a phone is connected
       11:24:43  the identity is not announced: a phone is connected

3. **A phone that took the socket and then said nothing could hold the
   connection open for good.** There was no clock on the handshake, so a
   phone that accepted the connection and then went quiet left the Mac
   waiting on it for ever.

**What the reference clients do.** The stock desktop client calls the address
it heard the device at, never a name: `LanLinkProvider::deviceDiscovered`
dials `device->getNetworkAddress()`, and `recoverConnectionError` sends the
identity datagram back to the peer when a connection fails. The stock Android
client connects to the address the datagram came from
(`LanLinkProvider.udpPacketReceived`) and leaves a second to the other side to
send its encrypted identity.

**The fix** (`cee0dbc`).

- A plain address is told apart from a name, and the Mac keeps the address it
  heard the phone at. A name can stand for several addresses, and looking it
  up costs the network seconds.
- The Mac calls a phone it hears from, the way the reference clients do, when
  it has no connection to it. The call is rate limited to one every fifteen
  seconds, so a phone that announces itself every few seconds is not called
  every few seconds.
- A connection that reaches an address the phone has left is given up, and
  the phone is called at the address it was heard at.
- A pending connection to another address is cleared when a different one
  identifies itself, so it cannot keep the phone from being called again.
- A phone that takes the socket and then says nothing is given up on after
  ten seconds, which is how long the stock Android client waits on the
  socket.
- The Mac announces itself while one of its phones is away, so a phone that
  comes back can find the Mac even when another phone is connected.

**The texts went out when the app was started again** — twice, once for each
waiting text. That is the second half of the bug: the queue was flushed when
the app started, but not when the link came up. The link came up and the
phone was still "connected" in the Mac's records, so the app never saw the
change and never flushed the queue. The self-test now covers the flush at the
moment the link comes up, not only at the moment the app starts.

### T-08, run again — the queue works, the phone never sent the text

The test was run again on 2026-11-30, in the late evening. The first half of
the test passed on its own:

    20:16:34  dropped kdeconnect.sms.request: the link … is not ready
    20:16:34  the phone was away, so the text waits for it

The bubble said **Waiting for the phone** and offered **Do not send**. The
phone came back at 20:17:02 and called the Mac itself:

    20:17:02  link 62f466… in@::ffff:192.168.1.140 state: handshaking
    20:17:02  link 62f466… state: ready
    20:17:02  sending a text that waited for the phone
    20:17:02  sending kdeconnect.sms.request

The text went out by itself the moment the link was up. That part of the fix
works.

**The bubble did not end as *Android reported sent*.** Thirty seconds later it
said **Android status unavailable**:

    20:17:32  Android did not confirm the text in time

**What the phone's own answer says.** The Mac asked for the conversation every
ten seconds while the bubble was waiting, and the phone answered the same way
every time, from before the text was sent until long after the bubble gave up:

    20:15:37  the phone sent 48 texts, 20 of them its own sent copies
    20:17:11  the phone sent 48 texts, 20 of them its own sent copies
    20:23:08  the phone sent 48 texts, 20 of them its own sent copies

The count never moved. A text the phone sends leaves a row in the phone's own
message list — that row is the proof that it went out, and it is the only proof
there is. The phone's list of that conversation did not grow by one, so **the
phone never sent the text**. There was no echo to miss, and no match that went
wrong: the app never claimed the text was sent, and it never claimed it failed
either. It said what it knows, which is that Android never answered.

**The stock desktop client has nothing better to say.** It does not even draw a
bubble: it sends `kdeconnect.sms.request` and waits for the phone's own row to
come back. A text the phone never sends simply does not appear. CKonnekt draws
the bubble at once, which is friendlier, and it says **Android status
unavailable** when the phone does not answer in time.

**What is left to find out.** The phone's answer to the conversation says 48
texts and 20 of them its own sent copies. The Mac's store holds 46 of that
conversation's rows and 19 of them its own sent copies. Two rows the phone has
never reached the Mac, one of them a sent copy. The Mac cannot say more from
the log alone, because the log may not hold a text. The app now says what it
can:

- the conversation every batch belongs to, so a missing row can be found,
- how many of the phone's rows are new to the Mac, and how many of those are
  the phone's own copies of a text it sent,
- what became of the phone's own copies: how many matched a bubble, how many
  could not be told apart, and how many matched no bubble at all.

The next run of T-08 will say which of these it was. The phone's own Messages
app will say the rest: if the text is not in the conversation there, the phone
did not send it, and the question is then on the phone's side — the KDE Connect
app needs the **Send SMS** permission, and the send can fail without a word.

**One thing the Mac got wrong while looking for this.** The open conversation
was asked for again every ten seconds for as long as it held a text the phone
had never answered. That text could not be confirmed by another question about
the same conversation — the phone had already said everything it was going to
say about it — and the question was kept up anyway. The conversation is now
asked for again only while a text is on its way, and a text the phone never
answered is asked for once more when the phone comes back. The stock desktop
client does not poll for a status at all.

### T-08, run a third time — the text was lost, and the phone could not be reached

The third run was on 2026-12-01, in the afternoon, with the phone in hand.
The test was the same one: the phone's WiFi was turned off, a text was written
on the Mac, and the WiFi was turned back on. **Both halves failed**, and they
failed for two different reasons.

**The text was lost.** The bubble did not say **Waiting for the phone**. It
said the text was sent, and then it said Android had not confirmed it:

    13:16:31  sending kdeconnect.sms.request
    13:17:01  Android did not confirm the text in time

The text had left the Mac while the phone's WiFi was off. The link was still
up in the Mac's own records — the socket had not noticed yet — so the packet
went into a socket that was going nowhere, and the bubble was left in a state
that said nothing could be done about it. The text was not in the queue, so
nothing sent it again when the phone came back.

**The phone could not be reached.** This is the half that matters, because it
is the same fault as the earlier runs. The phone's WiFi came back, the Mac
heard it, and the Mac never called it:

    13:17:01  found 62f466ed… Liberty X at Android_64KPM57W.local:1716
    13:17:04  link 62f466ed… out@192.168.1.231 state: failed
    13:17:18  connect to 192.168.1.231 failed
    13:17:18  told 192.168.1.231 where this Mac is, after the call failed
    13:17:18  stopped trying 62f466ed…: it is offline, and the Mac waits for it

The Mac kept calling **192.168.1.231** — the address the phone had before its
WiFi went off — and gave up. The line above it says the whole story: the phone
was heard at a **name**, `Android_64KPM57W.local`, and the Mac kept the name
only as a string it could print. It never asked the network where that name
points now, so it never learned that the phone had come back at a different
address. The phone's address on this network moves: the log shows it at
192.168.1.106, .122, .134, .140 and .231 over one afternoon.

**What the reference clients do.** The stock desktop client resolves the SRV
target to a plain address and dials the address, preferring IPv4 and then
link-local IPv6 (`core/backends/lan/mdnsh_wrapper.cpp`, and the same in
`core/backends/avahi/avahidiscovery.cpp`). The stock Android client keeps the
**host name** in `MdnsDiscovery` and in `NsdResolveQueue`, and resolves it when
it needs the phone. So both sides of the reference pair keep a name and a
place to turn it into an address. CKonnekt kept the name and never turned it
into an address, which is the fault in the log.

**The proof that the name would have worked.** The phone called the Mac at
14:46:50, and it came from 192.168.1.134 — an address the Mac had never seen
the phone use:

    14:46:50  link 62f466ed… out@192.168.1.134 state: handshaking
    14:46:50  handshake done for 62f466ed… as server

Looking that name up at that moment gives that address. The Mac had the
answer in hand and had never asked.

**What is changed.**

1. **The phone's name is kept next to its address.** A phone that is heard at
   a name keeps the name, and a phone that is heard at an address keeps the
   address. Both are kept. The Mac calls the address first, and the name
   second, and the name is looked up when it is tried — so it gives the
   address the phone has *now*. The answer for a name that did not work is
   forgotten, so the next try asks the network again.
2. **A text that never left the Mac waits for the phone.** A text that was
   written while the phone was away goes out by itself the moment the link
   comes up. A text that was already on the wire keeps its own state, because
   the phone may have it.

**The one thing the Mac may not do.** A text that was on the wire may have
reached the phone. So it is not sent again on the Mac's own word: the phone's
own rows are the proof, and they are the only proof there is. When the phone
comes back, the Mac asks for the conversation the text went to. If the rows
hold the text, it is confirmed and not sent twice. If the rows do not hold
it, the text waits for the user, because a missing row is not a proof that
the phone never had it.

### T-08, run a fourth time — seven texts were sent twice

The fourth run was on 2026-12-02, in the early morning. The test was the
same one as before: the phone's WiFi was turned off, a text was written on
the Mac, and the WiFi was turned back on. **The text was not lost, but it was
sent twice**, and so were six older texts with it.

What the user saw:

1. The bubble said **Waiting for the phone** at once — the Mac knew the phone
   was away.
2. It then said **Android status unavailable** — the packet had left the Mac
   and Android had not reported a status in thirty seconds.
3. When the phone's WiFi came back, the last seven messages were sent twice:
   once at 06:18 and once at 06:35.

**What the store says.** The run used the release build, which writes no log,
so the store and the code are the evidence. Seven outgoing rows have the same
local send time, 06:35:35, and all of them are texts from earlier days:

    253  Testar Ckonnekt          2026-11-25
    328  Text from the Mac 0833   2026-11-30
    331  Waiting test 5522        2026-11-30
    332  Status test 2411         2026-11-30
    340  Status test 2411         2026-11-30
    401  T-08                     2026-12-01
    402  T-08                     2026-12-02 06:35:18  (the new test text)

**Why they went out again.** Two rules in the app did it, and both were the
Mac's own invention:

1. **A text that was on the wire went back into the queue when the phone went
   away.** A text that left the Mac and that the phone never confirmed was
   marked **Waiting for the phone** again, with the reason *The phone went
   away before Android confirmed this text*. That turned a text the phone may
   already have into a text the Mac thought it had never sent.
2. **A text the phone's rows did not hold was sent again.** When the phone's
   rows came back for a whole conversation, every queued text in that
   conversation was sent again — without asking whether the rows held the
   text, and without asking whether the rows could be told apart from a push
   of rows that changed.

The two rules together sent the seven texts again at 06:18 and again at
06:35:35, when the phone's WiFi came back and its rows arrived.

**What the reference clients do.** The stock desktop client sends one
`kdeconnect.sms.request` and has no queue and no retry at all
(`plugins/sms/smsplugin.cpp`, `SmsPlugin::sendSms`; `core/device.cpp`,
`Device::sendPacket` returns false when there is no link). The stock Android
client sends the message once (`plugins/sms/SMSPlugin.kt` calls
`SmsMmsUtils.sendMessage`, which calls
`Transaction.sendNewMessage(message, save = true)`) and catches everything
that can go wrong without telling the other side. **Neither client ever sends
a text twice.**

**What is changed.**

1. **The Mac never sends a text that was on the wire again on its own.** Only
   the user does, with **Send again** and the warning that it can deliver a
   duplicate. A text that never left the Mac still waits for the phone and
   goes out by itself when the phone is back.
2. **A text that was on the wire keeps its state when the phone goes away.**
   It says **Android status unavailable** and waits for the phone's rows.
3. **The phone's rows cannot confirm a text that never left the Mac.** A row
   with the same words belongs to something else until the text has been on
   the wire.

**Why the confirmation never came.** The test texts were sent to the phone's
**own number**, +46 70 511 47 6. A text that arrives over the network is an
*incoming* message on the phone, so the phone's own copy of it is not a sent
copy and can never confirm the bubble. The store shows this: one row of that
conversation, **Status test 2411**, is an incoming row with a provider id —
the phone's record of the text the Mac sent to it.

**What the next run has to do.** The test has to use another number, so that
the phone's own copy of the text is a sent copy. The bubble must then say
**Android reported sent**, and the phone must have the text exactly once.

### Why a text from Monday went out three more times

**The question.** A text written on the Mac on Monday 30 November at 10:03
to +46 70 530 64 99 (Jon Sörensson) reached the recipient three more times:
Tuesday 1 December at 21:16, Wednesday 2 December at 06:18 and at 06:35.
The Mac holds one bubble for that text, so the extra copies were not new
rows. They were the same row going out again.

**What the store says.**

- Row 329 is the only bubble with that text. Its `ZISOUTGOING` is 1, its
  `ZDATE` is 2026-11-30 10:03:19, and its `ZMESSAGEID` is a UUID
  (`FD3E37D6-4460-479F-9348-C745CD541712`), so the Mac wrote the bubble.
  `ZWENTTOTHEWIRE` is 1, so it left the Mac.
- It has no provider id and no provider date. The phone never sent back a row
  that belongs to this text, so the Mac never learned what the phone did with
  it. Its state is **unconfirmed**: the text was on the wire and nobody said
  anything about it.
- The text before it in the same conversation (row 298, 27 November) has the
  provider id 449 and the state **sent**. The echo works in this
  conversation; this one text is the one that never came back.

**How many texts were in that state.** Thirteen outgoing rows carry
`ZWENTTOTHEWIRE = 1` and the state `unconfirmed`: rows 253, 309, 311, 313,
315, 326, 328, 329, 331, 332, 340, 401 and 402. They are all the texts the
Mac sent and never got a confirmation for. Before the fix, all thirteen were
put back in the queue when the phone went away, and every one of them could
be sent again.

**When the phone came back.** The times the extra copies arrived are the
times the phone's WiFi came back.

- Tuesday 1 December: the Mac's link to the phone failed at 20:57:20
  (`link 62f466ed… out@192.168.1.207 state: failed`) and the Mac stopped
  trying. The phone was not connected from then; the last line before the
  quiet stretch is 21:16:09, and at 21:31:40 the phone is connected again.
  The recipient's first extra copy came at 21:16.
- Wednesday 2 December: 06:18 and 06:35 are the two times the phone's WiFi
  came back in the fourth run of T-08.

Every extra copy went out in the same minute as a reconnect of the phone.

**What the Mac did, proven.** Seven of the thirteen went out again in one
batch at 06:35:35 on 2 December — rows 253, 328, 331, 332, 340, 401 and 402
all carried the same send time — and the same seven had gone out at 06:18.
Those are the texts in the conversation with the phone's own number. The
build that ran then was the release build, which writes no log, so the store
and the code are the evidence.

**What cannot be told apart yet.** The Mac's own rules were one cause. The
other is the phone. This text never came back to the Mac, so the Mac holds
no record of what the phone's messaging app did with it. An app on the phone
that holds a message and sends it again when the phone has connectivity
again would give the same pattern: a copy in the same minute as every
reconnect. The Mac cannot see that and cannot stop it.

The next run separates the two. The log says every time the Mac puts a text
on the wire (`sending kdeconnect.sms.request`). If the log shows one send
and the phone's messages app shows two deliveries, the phone sent it again.
If the log shows two sends, the Mac did it. The build that is running now
cannot send it twice on its own, so the log must show one send.

**What is changed** is written down above, in the fourth run of T-08.

### T-12 The phone rings under the new name — pass

The action is called **Locate** now. It sends the same packet as before
(`kdeconnect.findmyphone.request`), and the phone's answer is unchanged: the
ringtone on the alarm stream, the torch if the user turned it on, and an
ongoing banner titled **Found it**. Swiping that banner away stops the sound —
it carries a delete intent that the phone reads as "found it".

The test was run on 2026-12-01 and passed:

1. **Locate** on the device card.
2. The phone rang.
3. The button said **Locating** while it did.
4. The phone showed the banner titled **Found it**.
5. Swiping the banner away stopped the sound.

**What the Mac cannot know.** The phone's plugin sends no packets back, so
the Mac never hears that the phone was found. The stock desktop client says
nothing either, and its own DBus method is called `ring`. The banner on the
phone is the only answer there is, and it is the reason the action is called
Locate rather than Ring.

### T-06 — still to do

No alert with buttons was tried during the session. The phone has to send an
alert with a **Reply** action, the buttons have to show up in Notification
Center, and pressing one has to do what it says on the phone.

### The menu bar icon — macOS places it, and keeps it where the user put it

This one was measured on 2026-12-06, on this Mac, without the phone.

**The complaint.** The icon was not in the menu bar. A status item made the
ordinary way landed off the left edge of the screen, at x = -3888, while the
screen runs from 0 to 2560. The icon could not be seen or clicked.

**It is not the app's doing.** A probe with nothing in it but
`NSStatusBar.system.statusItem(withLength:)` landed in exactly the same place,
and so did the same probe inside a proper app bundle, launched through
LaunchServices. Every third-party status item on this Mac is treated the same
way.

**The cause is the Hidden Bar utility.** It leaves a spacer in the menu bar
that is 5016 points wide, and macOS puts a new item to the left of that
spacer, which is off the left edge of the screen. The system's own items sit
between x = 1404 and x = 2560.

**macOS owns the place.** The user dragged the icon out of the hidden part of
the menu bar, and macOS wrote the choice into the app's own preferences:

    NSStatusItem Preferred Position Item-0 = 1040

**It survives a restart.** The app was quit and started again, and the icon
came back in the same place: x = 1436 before the restart, x = 1436 after it.

**What is changed.** The item is given a name of its own, `CKonnekt`, because
the name is the key macOS remembers the place under. Without a name macOS
calls the first item `Item-0`, which depends on the order the items were made
in. The place macOS remembered for the unnamed item is carried over to the
named one, so the icon does not move when the app is updated. With the name in
place the item was measured at x = 1474, on screen, after a restart.

The app never sets a place of its own. It gives the item a name and lets
macOS do the rest, so a Mac with Hidden Bar and a Mac without it are the same
to the app. The drop view rides on the button, so the icon takes a file drop
wherever macOS puts it.

### T-07 A text goes out, and the phone never reports a status for it — 2026-12-07

The session ran on 2026-12-07 with the self-signed build and the app in
`--session-check` mode. The text went to the user's own number,
**+46 70 265 57 11**, so that it could be read on the phone.

**The Mac sent it once.** The whole log file holds one
`sending kdeconnect.sms.request` line, and it is this one:

    [14:51:43.038] [CKonnekt] sending kdeconnect.sms.request
    [14:51:43.040] [CKonnekt] sending kdeconnect.sms.request_conversation

The bubble in the store is the matching one: an outgoing row with a UUID
message id, `wentToTheWire = 1`, and the state **Sent from Mac**.

**The phone answered, and the answer held no sent copy.** The phone pushed its
rows back in a burst between 14:51:43.737 and 14:51:45.139. The Tomas thread
(phone thread 2) came back with 7 rows, 3 of them the phone's own sent copies
— all of them rows the Mac already had. Phone thread 7 (Lars Björnson) came
back with 1 row, the 😎 sent copy, also already known. The flush says what
was actually new:

    [14:51:45.919] [CKonnekt] 6 of the phone's texts are new to the Mac, 0 of them its own sent copies

Provider id 552 never reached the Mac at all. The only row that carries the
test text is provider id **553**, and it is an **inbox** row: `isOutgoing = 0`,
no delivery state. The Mac stored it as an incoming message of its own, next
to the bubble. Android filed the text that the Mac asked the phone to send in
the inbox, not in the sent box, so Android's provider never wrote the type-2
row that would have meant "sent".

**Nothing went wrong on the way.** None of the matcher's problem counters
were printed — not one ambiguous echo, no retired id, no unattributed
attempt, no sent text left without a bubble, and no "a sent text from the
phone does not match the bubble with the same text". The silence is the honest
outcome: there was no sent row to match, so there was nothing to report.

**The bubble therefore reads "Android status unavailable".** After the 30
seconds it waits, the state changed from **Sent from Mac** to **Android status
unavailable**, with the reason "Android status is unavailable for this text.
It may still send; sending again can deliver it twice." No provider id was
written on the bubble, because there was none.

**The phone had it anyway.** In the same burst the phone sent its own
notification for the text: `com.android.messaging:sms::2|10154`, delivered as
"**[Tomas Friberg]**". The phone received the text and raised a notification
for it. The protocol has no place to put that fact: the notification channel
and the SMS-status channel do not meet.

**What this proves about the reference.** The stock desktop client has no
delivery-status model at all — it reads the Android `type` field for one thing
only, to decide which side of the conversation to draw the message on
(`isOutgoing()` in `models/conversationmessage.cpp`, `sentByMe: model.fromMe`
in `smsapp/qml/ConversationDisplay.qml`). It draws no bubble of its own for a
text it sent, and it never asks for a status. For this text the phone's row
is an inbox row, so the stock client would show the text as a message that
came *in*, with no word about it having been sent. CKonnekt's ladder is ours
and is deliberately richer; the evidence under every state above **Sent from
Mac** is the reference's evidence — the phone's own provider row — and nothing
else.

**The rule that held.** The Mac never sent the text again. The text stayed
where it was, with **Send again** offered to the user and never pressed, and
the app's own report says the same: *the app did not send the text twice on
its own*.

**The scale of it, in the whole store.** Exactly **one** bubble the Mac ever
drew has been confirmed by a phone row: row 320, on 2026-11-29. Every other
Mac bubble is either **Not sent** (6 rows) or **Android status unavailable**
(14 rows). The 177 outgoing rows that carry a provider id are the phone's own
sent texts, echoed back — not confirmations of the Mac's bubbles.

**What the user saw, and what changed.** The phone's inbox row for the text
was stored as a message of its own, next to the bubble, so the conversation
read **T-07 1417** twice: once as the Mac's own bubble, and once as a message
that came in. The stock desktop client shows the text once, because it draws
no bubble of its own and shows the phone's rows only. CKonnekt keeps its
bubble, so the phone's own copy now joins the bubble it belongs to: the same
words, the same conversation, and the row comes back while the phone is still
answering for that text. The bubble then says **The phone has this text**, and
it is no longer offered for sending again, because the phone's message
database holds a row with these words. The rule is narrow on purpose: the
protocol cannot say that a row is the phone's copy of a text the Mac sent, so
a row that arrives long after the send, or for another conversation, stays a
message of its own.


### The session on 2026-12-08 — the double row is gone, and the bubble is quiet

The session continued with the self-signed build and the app in
`--session-check` mode. The phone held the user's own number, and only the
user's own number and the wife's number were touched.

**The fold works on the real phone.** The two bubbles from 2026-12-07, **T-07
1417** and **T-08 2021**, had their own rows in the store beside them: the
phone's inbox rows 553 and 555, stored as messages of their own. When the app
asked the phone for those conversations again, the phone sent the rows back
and the rows joined the bubbles:

    [13:14:25.052] [CKonnekt] 1 of the phone's copies of the Mac's texts joined their bubbles
    [13:15:20.473] [CKonnekt] 2 of the phone's copies of the Mac's texts joined their bubbles

The store now holds no row 462 and no row 464. The two bubbles carry the
phone's own provider ids, 553 and 555, and their state is the new
**phoneHasIt**. The conversation reads **T-07 1417** once, and **T-08 2021**
once.

**The bubble was made quiet.** The user saw the status line of a bubble
holding a warning triangle, a paragraph of help text, and a button, and said
that this was noisy rather than helpful. The line under a bubble now holds
the time and one word:

    16:39 · sent
    16:39 · not sent

The explanation lives in the tooltip, and **Send again**, **Try again** and
**Do not send** live in the bubble's menu. Right-clicking the line under a
bubble opens that menu, and the text itself keeps the system's own **Copy**
menu. Sending again asks first, and the question says that the phone may get
the text twice.

**Alerts from the phone reached the Mac all day.** With the self-signed
build, Notification Center took them:

    [13:35:59.099] [CKonnekt] delivered notifications: … [Apps are up-to-date]
    [14:56:08.125] [CKonnekt] delivered notifications: … [Vehicle Status]

The App Store's alert and the Kia app's alert were delivered once each. The
Relai alert was not shown, because the user has blocked that app in
CKonnekt's settings:

    [16:34:55.375] [CKonnekt] the alert from Relai is blocked

The Waze alert at 17:14:51 is in the Mac's own list of the phone's alerts,
read from the running app's window.

**An alert the phone replays is recorded, not shown.** The Messaging app's
alert came back with the phone's answer to the Mac's question about the
alerts it already had, and the phone marked it as one the user has already
seen:

    [13:13:16.449] [CKonnekt] the alert from Messaging was recorded quietly

That is the reference's rule: the phone sends the alerts it already had with
`silent: true`, and the stock desktop client keeps those in its list and
shows no popup for them.

**What the reference says about the buttons (T-06).** The phone's own KDE
Connect notification is never sent to the Mac: the Android plugin returns
early for its own package, so the notification in the phone's shade carries
no buttons either. What arrives is the title of an action the alert of
another app carries, such as **Mark as read** or **Archive**. An action that
opens a screen, such as **Answer** on Android 12 and later, never arrives,
and a direct reply comes on its own as `requestReplyId`, which the Mac
answers with `kdeconnect.notification.reply`. A private alert reaches the
Mac without its content, so there is nothing to show and nothing to press.
T-06 therefore needs an alert from another app that has buttons, and the
script says so now.

### The tests the user ran — reported passing on 2026-12-09

These nine were run against the real phone before 2026-12-09 and the user
reports each of them as passed. The Mac's own records are written beside each
one. Where the record is gone — the debug log rotates at two megabytes — the
pass rests on the user's account, and that is said so rather than dressed up
as a reading from the app.

**T-06 The alert's own buttons — pass.** An alert from an app that has
buttons showed its button on the Mac, and pressing it did what it said on the
phone. The notification packets are in the log but the log records the kind
of packet and never its body, so no button title is kept anywhere. The
reference finding above explains why the phone's own KDE Connect alert could
not be the one.

**T-10 A file comes from the phone — pass.** The Mac's transfer table holds
two files that came from the phone, both finished with every byte counted,
and they are the only ones it holds:

    2026-11-21 13:16  fromPhone  Screenshot_20261121-131611.png  done  175 612 of 175 612
    2026-11-21 13:16  fromPhone  Screenshot_20261121-131644.png  done   45 943 of  45 943

That the Files page showed them and that they opened is the user's account.

**T-11 The clipboard goes both ways — pass.** The clipboard table is the
record of it: 20 entries, 12 copied on the Mac and 8 that arrived from the
phone, 18 of them text and 2 of them pictures, each carrying the phone it
came from. The two directions are in it on the day itself:

    2026-12-09 11:00  text   from the phone   100 characters
    2026-12-09 19:14  text   from the phone    52 characters

That each one pasted on the other side is the user's account.

**T-14 The phone's files — pass.** The Mac read the phone's file list over
SFTP and opened a file from it. The SFTP request is not stored, and the log
line for it has rotated away, so this one rests on the user's account.

**T-15 The phone's contacts — pass.** The store holds the phone's contacts:
1 076 of them, from the phone. Searching by name and by number and dialling
from the result were checked at the same time as S-022, which recorded the
same run.

**T-17 The pointer and the keyboard — pass.** The Mac moved the phone's
pointer, clicked, and typed, with the Accessibility grant the session check
still reports as granted. Remote input is not written to the debug log at
all — it carries no packet body and no kind either — so the pass rests on the
user's account.

**T-18 Presenter and media keys — pass.** The same run covered the presenter
arrows and the media keys. As with T-17, nothing of it is kept, so the pass
rests on the user's account.

**T-19 The app starts at login — pass.** The login item is registered and
enabled on this Mac, which is the Mac's own record of it:

    Identifier: 2.com.ckonnekt.app
    URL: file:///Users/tomas.friberg/Applications/CKonnekt.app/
    Type: app

That the app came up by itself after a logout and a login is the user's
account.

**T-20 The menu bar and the window — pass.** Opening from the menu bar
brought the window forward, closing it left the app in the menu bar with no
Dock icon, and opening it again brought the Dock icon back. The menu bar
position the system remembers is in the app's own preferences
(`NSStatusItem Preferred Position CKonnekt = 1089`), which is the same
mechanism the status item test measures.

**What these nine settle.** The stories they belong to — S-009, S-012,
S-015, S-018, S-019, S-021, S-024, S-026, R-001 and R-002 — now have their
live test. Two things are still not settled, and they are not in this list:

- **T-22, calling the phone again by hand.** The link coming back on its own
  is T-01, which passed. The reconnect by hand from the menu has not been
  run.
- **T-16, the calls that came in.** It needs a second phone to ring this one.

### T-09 dropped from the menu bar, and a file larger than the old limit — pass

The drag went to the menu bar icon, not the Files page. An 80 MB disk image
went out in 256 kB pieces and finished with every byte counted:

    20:31:44.862  sending kdeconnect.share.request
    20:31:45.135  transferProgress(…, 262144/80647966)
    …
    20:31:5x.xxx  transferFinished(…, ok: true)

The transfer table agrees: `Rex-1.0.0-2275.dmg`, 80 647 966 bytes sent of
80 647 966. That is R-003's live test and S-016's file drop in one gesture,
and it is the largest file the app has ever sent.

### A folder dropped on the menu bar — nothing happened, and that is now a sentence

Dropping a folder did nothing at all. The drag was accepted and then nothing
was sent and nothing was said, which is the worst of the three possible
answers.

**What was wrong.** There were three places a drop could land, and they did
not agree. The menu bar icon opened a folder and sent the files inside it.
The window's drop target did the same. The Files page handed the folder
straight to the send path, which builds a transfer row from a directory and
returns without sending anything — so the page was silent. The menu bar's
own expansion was not obviously better: a drop that sent four files out of an
app bundle (`Info.plist`, `InfoPlist.strings`, `CodeResources`, `HoRNDIS`)
looked like a success and was not one.

**The decision.** 1.0 sends files, not folders. Sending a folder needs a
shape, a rule for hidden files, and a limit counted across the whole drop,
and none of that is worth a stable release. R-009 carries it.

**The fix.** One rule, `DroppedFiles.outcome`, is asked by all three places.
A file is sent. A folder is refused with **Folders are not sent yet. Drop the
files inside it, or use Send File…**. A drop of more than 50 files is refused
with one sentence. A drop that holds nothing that can be sent says so. The
Files page now uses `.dropDestination`, so it reads the whole drop at once
instead of loading each item by itself.

**What is still to be seen on screen.** The Files page's own drop path is the
one that was silent, and a drop cannot be driven by the accessibility driver.
It is built, its rule is covered by six unit tests and two self-test checks,
and the folder sentence is to be confirmed by hand.

### T-22, the reconnect by hand — the button fired, and two faults were found under it

The user pressed **Reconnect Liberty X** twice while the phone read as
Offline, on 2026-12-09 at 20:46 and 21:19. Both times the Mac dialled at
once — the log shows the burst of tries starting within milliseconds of the
press — and both times the phone could not be reached, so the Mac gave up
and waited, the way it is built to. The button was never the problem. Two
faults were underneath it, and they explain why "only a restart of the app
ever connects".

**The first fault was mine, and it made the Mac deaf.** Between 20:41 and
20:42 the self-test and the unit tests were run while the live app was
connected. A second copy of the network stack was bound to the same
wildcard UDP port the app was listening on, and from then on the app could
announce itself but never heard a single datagram from the network: the
phone's and Vostok's announces arrived on the wire and were delivered to
nobody. A sighting never fired, so the Mac never re-dialled a phone that
was announcing itself. Relaunching the app made a fresh bind, and the
phone's announce was heard within a minute — at 21:56:44, then again after
the rebuild at 22:17. This is why a restart always connected.

**The second fault was the phone's, and it made the phone mute.** From
20:32:58 the phone's KDE Connect app had been frozen by GrapheneOS. Its
TCP port still accepted connections — the kernel holds the socket — but
every TLS handshake was reset by the frozen app (`errno 54` from this Mac),
and it sent no announces at all. The phone's own app said the paired Mac
was **not reachable**, which is the same fact from the other side. Nothing
the Mac can do reaches a phone whose app is frozen; the stock desktop
client waits for the phone to announce itself, and so does this one.

**What changed in the app.** Reconnect now does what the user means by it.
It binds the announce socket again — a fresh bind, the thing a restart
does — and starts the search over, before dialling the last known address.
A socket that had gone deaf is therefore healed by the press instead of by
a restart. The dial failure log now carries the port it tried
(`connect to 192.168.1.233:1716 failed: …`), so the next diagnosis starts
from the answer instead of from a guess. The card still flashes
**Connecting…** while the burst runs.

**What is left for T-22.** One clean run with the fixed build: turn the
phone's Wi-Fi off, wait for **Offline**, press **Reconnect**, turn the
Wi-Fi back on. The launch path — the same code Reconnect calls — has
connected on its own three times today, at 19:14, 21:55 and 22:17.

### T-22, the clean run — Reconnect finds the phone at an address it never had

On 2026-12-18 the fixed 1.0.0 build was tested with the phone in hand, from
a state the Mac had never seen. The phone's Wi-Fi had been switched off and
on through the day, and the router gave it a new address every time; this
run ended with the phone at a new address and a new randomized Wi-Fi MAC.

1. At **14:39:28** the Wi-Fi was switched off. The link failed at once, the
   card went **Connecting…**, and the Mac tried the stored address and the
   stored name for about a minute.
2. The user pressed **Reconnect** at **14:39:57** while Wi-Fi was still off.
   The log says `the announce socket is bound again`. The tries failed cleanly,
   and when the phone rejoined the network at `192.168.1.223` with a new
   mDNS name (`Android_8BNXN77M.local`) the Mac connected to it at 14:40:23.
3. Wi-Fi was switched off again at **14:41:29**. The tries exhausted at
   **14:42:13** and the Mac logged `stopped trying 62f466ed…: it is offline,
   and the Mac waits for it`. The card read **Offline**.
4. **14:42:29.916** — **Reconnect** pressed with the phone unreachable. The
   log has `the announce socket is bound again`, the burst dials `.157:1716`
   and fails with `ChannelError 0`, the name does not resolve, the Mac tells
   the phone where it is, and the card returns to **Offline** when the burst
   ends at 14:42:57.
5. Wi-Fi was switched back on. The phone was now at **`192.168.1.102`**, its
   fifth address of the day, with a name the Mac had not stored.
6. **14:43:58.025** — **Reconnect** pressed while the card read **Offline**:
   - `14:43:58.025  the announce socket is bound again`
   - `14:43:58.039  found 62f466ed… Liberty X at Android_8BNXN77M.local:1716`
   - `14:43:58.099  link 62f466ed… in@::ffff:192.168.1.102 state: handshaking`
   - `14:43:58.128  link 62f466ed… in@::ffff:192.168.1.102 state: ready`

The card went **Connected** and the phone's packets followed within the
second. **Pass:** the press healed its own discovery, found the phone under
a name it had not known, and the phone dialled in from an address it had
never had before.

### S-010, inline reply from the Mac notification

The wife's phone sent an SMS to Liberty X at **14:46:28**. The phone sent
`kdeconnect.notification` for `com.android.messaging`, the Mac posted the
alert with a **Reply** action, and the reply was typed and sent from the Mac
notification at **14:46:46**.

- The log records `14:46:46.462  sending kdeconnect.notification.reply`.
- At **14:46:46.965** the phone sent `kdeconnect.sms.messages` for the
  conversation with the reply as the phone's own sent copy.
- The reply also shows on the Mac's Notifications page as **Me: Test reply
  frin Mac** (the user's typed text).
- The reply arrived at the other phone. **Pass.**

**One thing seen along the way.** While the SMS alert was being posted, the
Mac tried to fetch the notification icon from the phone's payload port and
the phone refused both `1740` and `1741` (`Connection refused`), so the
alert had no app icon. It did not affect the notification, the Reply action
or the reply itself; the same phone has served payload transfers on 1740
before (T-15, T-16). It is written down here because it happened.

### S-027, a missed call fills the Calls page

At **14:44:58** the wife's phone called Liberty X and let it ring out.

- The phone sent `kdeconnect.telephony` at `14:44:58.898` and again at
  `14:44:58.910` (ringing, then the end of the call).
- The Calls page shows **Carina Olsson — Missed — just now** at the top,
  under **Live incoming-call history** and **Last call event received this
  session: just now**.
- The missed-call notification and the call-log notification also mirrored
  in the Notifications page. **Pass.**

## The third session — 2026-12-25, reconnect reported broken

**Report.** The user pressed Reconnect on the phone's card and the phone
stayed Offline. The app was the release build of the seasonal branch.

**What the network said.**

- The store held the phone at `192.168.1.191:1716`, last seen 10:40. Ping
  to that address lost every packet and a TCP connect was refused: the
  address was dead. The phone's DHCP lease had moved it.
- mDNS still browsed the phone (`62f466ed…` on two interfaces), and other
  devices resolved their SRV records at once. The phone's own SRV did not
  answer for the better part of an hour: `dns-sd -L` hung at 10:58 and
  11:08 while resolving a desktop beside it instantly; the same query
  answered at 11:21 with `Android_R46OV2ZG.local`. The phone's mDNS
  responder was half-wedged: browse answered, resolution did not.
- Once it answered, the chain was healthy end to end: SRV →
  `Android_R46OV2ZG.local` → A `192.168.1.230`, pingable, and TCP 1716
  connectable.

**What the app did** (debug build with `--session-check`, its log):

- 11:30:51 the sighting resolved and the Mac dialled the new address at
  once. The first outbound attempt failed with a benign transport error
  while the phone dialled in at the same moment; the inbound link
  completed its handshake, the outbound one took over as the last
  handshake, and the stored address updated to
  `Android_R46OV2ZG.local:1716`. The release build reconnected the same
  way when it replaced the debug build.

**Conclusion — no app bug.** Reconnect dials the last known address, the
way the reference clients dial; with the stored address dead and the
phone's mDNS unresolvable there was no fresh address to dial and the
phone did not dial in either. Everything recovered when the phone's
responder answered. Written down because the same half-wedged responder
can hide a working app behind a broken-looking one: before blaming
Reconnect, resolve the phone's SRV record by hand.

**Two observations along the way.**

- A release build writes no debug log, and unit-test processes share the
  app's own Logs folder, so the real log can hold test traffic between
  live sessions. The log lines of a live session start where the app
  process starts.
- The established inbound TCP links seen during the diagnosis belonged to
  the two omarchy desktops, not to the phone; the store's
  `reachable` flag lagged until each handshake finished.
