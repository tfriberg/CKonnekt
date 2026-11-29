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

