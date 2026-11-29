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

