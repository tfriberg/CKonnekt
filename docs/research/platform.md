# macOS platform

Research for CKonnekt. Done 2026-11-18.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

## Findings

| Capability | API | Entitlement / Info.plist | Notes |
| --- | --- | --- | --- |
| Bonjour discovery | `DNSServiceBrowse` from `dns_sd` | `NSLocalNetworkUsageDescription` | Network.framework is stopped by the Local Network check, `dns_sd` is not |
| Bonjour advertise | `DNSServiceRegister` from `dns_sd` | `NSBonjourServices = ["_kdeconnect._udp"]` | Instance name must be the device id |
| TLS with client cert | `NWProtocolTLS.Options` plus `sec_protocol_options_set_local_identity` | none | Identity comes from the Keychain |
| Peer cert pinning | `sec_protocol_options_set_verify_block` | none | Compare the peer cert fingerprint to the pinned one |
| Self-signed peer | custom verify block | none | macOS will not trust a self-signed cert by default |
| Incoming TCP listener | `NWListener` | none | Works with `LSUIElement=1`, keeps the process alive |
| Notification mirror | `UNUserNotificationCenter` | `UNUserNotificationCenter` usage description | `UNTextInputNotificationAction` gives inline reply |
| Remove a mirrored notification | `removeDeliveredNotifications(withIdentifiers:)` | none | Matches the phone's dismiss |
| Clipboard read | `NSPasteboard.general` with `changeCount` polling | none | macOS 26 adds an async `pasteboardItems` sequence |
| Clipboard write | `NSPasteboard.general.clearContents()` then `writeObjects` | none | Write text and images |
| Menu bar | `NSStatusItem` | none | Required, because `MenuBarExtra` cannot accept drag and drop. `autosaveName` lets macOS remember the place the user puts the icon |
| Drag and drop onto the menu bar | custom `NSView` in the status item with `registerForDraggedTypes([.fileURL])` | none | This is Bounce's signature trick |
| Launch at login | `SMAppService.mainApp.register()` | none | User can toggle it in System Settings |
| URL scheme | `CFBundleURLTypes` in Info.plist | none | For sending links from Safari |
| Finder Services | `NSServices` in Info.plist | none | "Send to phone" in the Finder context menu |
| Sandbox | `com.apple.security.network.client` and `network.server` | both | The sandbox forces an ephemeral port, which breaks the 1716 to 1764 range, so skip it |

### Entitlements and plist keys we need

```
NSLocalNetworkUsageDescription   "CKonnekt finds your phone on the local network."
NSBonjourServices               ["_kdeconnect._udp"]
NSBluetoothAlwaysUsageDescription  (only if we use Bluetooth pairing, we do not)
UNUserNotificationCenter usage description via Info.plist
```

`LSUIElement` should be `1` so the app lives in the menu bar with no Dock icon, but still able to open a normal window.

## Likes and dislikes

| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| Bounce Connect | Drop a file on the menu bar and it sends, no Dock icon, one window | Menu bar only can be confusing, setup asks for permissions all at once | [V] strings from the installed binary, `LSUIElement` absent so it has a Dock icon |
| KDE Connect macOS | Zero configuration, never in the way | Menu bar only, no window, Qt widgets in menus | [V] the installed app is `LSUIElement=1` |

Patterns: a menu bar presence is expected from this category. A real window is the thing Bounce added and the thing KDE Connect lacks.

## Feature matrix

| Feature | macOS support | Version one? |
| --- | --- | --- |
| Menu bar presence | `NSStatusItem` | yes |
| Menu bar file drop | `NSStatusItem` plus `NSView` | yes |
| Main window | `WindowGroup` plus `openWindow` | yes |
| Native notification mirror | `UNUserNotificationCenter` | yes |
| Inline notification reply | `UNTextInputNotificationAction` | yes |
| Clipboard both ways | `NSPasteboard` | yes |
| Launch at login | `SMAppService` | yes |
| Finder send-to-phone | `NSServices` | later |
| Safari send-to-phone | URL scheme plus Share Extension | later |
| Global hotkey | Carbon `RegisterEventHotKey` | later |

## Decisions

1. Build `NSStatusItem`, not `MenuBarExtra`. `MenuBarExtra` is SwiftUI-native but it cannot accept a dragged file, and the menu bar drop target is Bounce's most-liked feature. [K]
2. Skip the App Sandbox. The sandbox forces an ephemeral listening port, and the protocol needs a stable port in the 1716 to 1764 range so the phone can reach us. Distribution is a signed and notarized DMG, not the Mac App Store. [K]
3. Use `NSLocalNetworkUsageDescription` and `NSBonjourServices` for `_kdeconnect._udp`. The Local Network prompt appears on first use and must be requested before discovery starts. [V]
4. Use a custom `verify_block` for TLS. We pin the peer certificate fingerprint, and we separately check that the certificate CN equals the device id from the identity packet. The second check catches a swapped certificate even if the fingerprint store is somehow wrong. [V]
5. Poll `NSPasteboard.general.changeCount` on macOS 26 and use the async `pasteboardItems` sequence where available. Polling alone can miss a copy and paste cycle inside half a second. [K]
6. Use `UNUserNotificationCenter` for mirrored notifications, with `UNTextInputNotificationAction` for inline reply and a `removeDeliveredNotifications` call for dismissal sync. [V]
7. Talk to mDNSResponder through the raw `dns_sd` API, not through Network.framework. Network.framework evaluates the Local Network privacy policy and refuses to send, while mDNSResponder keeps working. [V]
8. Keep the credentials in the app's own folder, not in the login Keychain. An ad-hoc signature changes with every build, and the Keychain then asks for permission on every launch. [V]
9. Resolve the address of a phone before connecting, and try the addresses in the order that works: IPv4 first, then a global IPv6 address, then a link-local IPv6 address with its interface. [V]
10. Let macOS place the menu bar icon. The status item gets an autosave name, `CKonnekt`, so macOS remembers where the user dragged it and puts it back there after a restart. The app never sets a position itself, so Hidden Bar, or any other menu bar utility, is macOS's business and not the app's. [V]

## What we learned the hard way

### The Local Network prompt is answered by the running process

macOS records the answer per signing identity in
`/Library/Preferences/com.apple.networkextension.plist`. A denied record
looks like this:

```
DenyMulticast = true
MulticastPreferenceSet = false
```

The catch is that a running process keeps the policy it started with. When
the user allows access while the app is already running, the app has to be
restarted before the new policy applies. Until then, Network.framework
fails with `si_destination_compare: send failed: Invalid argument`.

Raw `dns_sd` is not affected by the denial, which is why the advertisement
and the browse both go through it. [V]

`Local Network` has no `tccutil` service, so `tccutil reset LocalNetwork`
fails. The records have to be removed by hand in System Settings, or by
deleting the plist as root. [V]

### `DNSServiceResolve` does not answer on a dispatch queue

On macOS 26, `DNSServiceResolve` never calls its callback when the
reference is scheduled with `DNSServiceSetDispatchQueue`. The same call
works through the legacy socket loop, and `dns-sd -L` resolves in an
instant, so the daemon has the answer. The modern API that does work is
`DNSServiceQueryRecord` with `rrType` 255, which returns the TXT record and
the SRV record in one batch. [V]

Two more things about the record query:

- mDNSResponder does not answer a record query for a service the same client
  registered. A test that wants to find its own advertisement has to
  register it from another process. [V]
- The SRV record holds the port and the host. The host is written as labels
  with a length in front of each one, and the port is the third and fourth
  bytes, big endian. [V]

### The phone's Bonjour registration goes stale

The phone's `_kdeconnect._udp` service keeps its PTR record but loses the
SRV and TXT records, and sometimes the PTR as well. The service comes and
goes while the phone stays reachable. The UDP identity broadcast on 1716
does not go stale, so it is the path that keeps the app working. [V]

The identity record and the address record do not always arrive together.
The identity is reported as soon as the TXT record arrives, even when the
SRV record is missing, and the device is reported again when the address
turns up. A phone without an address is still worth listing: the phone
opens a connection to this Mac when it hears the broadcast, and that
connection carries the address. [V]

### The phone answers the broadcast, it does not send one

The Android app sends its identity broadcast when it starts and when the
network changes. The stock desktop client does the same: it broadcasts when
it starts and when the network changes, and it sends one datagram back to
the peer when a connection failed, so that the other side can connect the
other way round. Neither of them repeats the broadcast on a clock. [V]

The way to find an Android phone is the other way round: this Mac announces
its own identity, and the phone opens a connection to the port in that
announcement. [V]

The announcement must not be repeated while a phone is connected. A phone
that hears an announcement opens a connection, and the new connection
replaces the old one. Every replacement asks the phone for all of its
conversations again, which is a hundred and twenty packets, and the phone
makes a TLS handshake every time.

Measured on this Mac: the announcement went out every thirty seconds, and
the phone opened a new connection ninety-one milliseconds after the first
announcement. The announcement is now quiet while a phone is connected, and
the CPU the app used went from about nine per cent of a core to almost
nothing.

So this Mac announces itself when it starts, when the user asks for a scan,
when the name changes, and on a clock — but the clock is quiet while a
phone is connected. [V]

### The name of a phone is looked up once

The desktop client connects to an address, not to a name: the discovery
hands it a `QHostAddress`, and the socket is opened on that address. The
name is never resolved, so a phone that is gone costs a refused connection
and nothing more. [V]

This Mac is found by a name, because the Bonjour record carries one. A name
the network does not know takes five seconds to say so. The Mac asked the
network for the name and then asked the socket library for the same name,
so it waited twice, and the three tries of a burst waited six times. The
name is now looked up once, the answer is kept for a moment, and the socket
is given the addresses instead of the name. A phone that is gone now costs
one lookup instead of six. [V]

### macOS decides where the menu bar icon sits

On this Mac a newly made status item lands off screen, at x = -3888, while the
screen runs from 0 to 2560. The icon cannot be seen or used there. [V]

It is not the app's doing. A probe with nothing in it but
`NSStatusBar.system.statusItem(withLength:)` lands in exactly the same place,
and so does the same probe inside a proper app bundle, launched through
LaunchServices. Every third-party status item on this Mac is treated the same
way. [V]

The cause is the Hidden Bar utility. It puts a spacer in the menu bar that is
5016 points wide, and macOS puts a new item to the left of that spacer, which
is off the left edge of the screen. The system's own items sit between x = 1404
and x = 2560. [V]

macOS owns the place, and the app does not take it. The user can drag the icon
out of the hidden part of the menu bar, and macOS remembers the choice:

    NSStatusItem Preferred Position Item-0 = 1040

That number is macOS's own, written into the app's own preferences. On the
next start macOS puts the icon back in the same place. Measured: the item was
at x = 1436 before the restart, and at x = 1436 after it. [V]

The item is given a name of its own, `CKonnekt`, because the name is the key
macOS remembers the place under. Without a name macOS calls the first item
`Item-0`, which depends on the order the items were made in. The place macOS
remembered for the unnamed item is carried over to the named one, so the icon
does not move when the app is updated. With the name in place the item was
measured at x = 1474, on screen, after a restart. [V]

So the app never sets a place of its own. It gives the item a name and lets
macOS do the rest. A Mac with Hidden Bar and a Mac without it are then the
same to the app: macOS puts the icon where macOS wants it, and the user's
choice survives a restart either way.

### A link-local address needs its interface

The address of the phone can be a link-local IPv6 address, and a connect to
such an address fails when the interface is not part of it. The name of the
phone answers with both a link-local IPv6 address and an IPv4 address, and
the order they come in is not the order that works. [V]

The address is resolved here and the addresses are tried in turn: IPv4
first, then a global IPv6 address, and a link-local IPv6 address last. A
link-local address carries the name of its interface after it, which is
found by the prefix when the answer does not bring one. [V]

Before this, the connect went to the link-local address and failed with
`NIOSSL.NIOSSLError error 0`, because the socket had nowhere to send the
packets. [V]

### App Nap was suspected, and was not the cause

With the window closed the app runs as a `UIElement` process with no
visible windows — the shape macOS App Nap throttles and App Sleep
(macOS 12 and later) suspends. On 2026-12-19 the phone could not reach
the Mac for an hour, and the menu-bar-only state was the obvious suspect:
a `sample` of the process showed its threads idle, and no
`beginActivity` or `NSAppSleepDisabled` existed anywhere.

The suspect was wrong. The app was alive the whole time. The real cause
was in the call rule: the Mac believed the phone was connected over a
link whose app had wedged — the phone's kernel answers TCP keepalive
probes, so the link looked healthy — and the rule said to leave a
connected phone alone. The phone announced itself every few seconds; the
Mac never called it again. See `protocol.md`, Discovery, for the
reference behaviour that fixes it.

The App Nap opt-out is kept anyway, as cheap insurance for an app whose
whole job is timers and sockets:

- `NSProcessInfo.beginActivity` with
  `NSActivityUserInitiatedAllowingIdleSystemSleep`, begun in the app
  delegate and held for the life of the app. It stops App Nap throttling
  without keeping the Mac itself awake.
- `NSAppSleepDisabled = true` in Info.plist, which stops App Sleep, the
  suspension of apps without windows.

Two tool notes from the same hunt, both hitting the debug build and not
the release app: a bare debug binary from `.build` has no bundle, and
`UNUserNotificationCenter.current()` raises the moment it starts; and a
debug binary with a fresh ad hoc signature loses the Local Network
permission the installed app was granted, so every TCP dial it makes
fails. Run a debug build inside a copy of the installed bundle, signed
with the same certificate.

## Open questions

- Does a `UNTextInputNotificationAction` in a menu bar app deliver the reply to the app delegate, or does it need a window? Test: present one and click Reply.
- What is the exact `sec_protocol_options_set_verify_block` signature on macOS 26 for a client that both presents an identity and verifies a peer? Test: write the prototype.
