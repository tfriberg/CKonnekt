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
back. It also asks every ten seconds for as long as the conversation the
user has open holds a text that is still waiting. The stock desktop client
does the same with its safety timer, which re-fetches the pending items when
the phone reconnects.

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

