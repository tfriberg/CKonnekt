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

