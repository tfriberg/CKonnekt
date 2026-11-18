# macOS platform

Research for OsxConnect. Done 2026-11-18.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

## Findings

| Capability | API | Entitlement / Info.plist | Notes |
| --- | --- | --- | --- |
| Bonjour discovery | `NWBrowser` with `.bonjour(type: "_kdeconnect._udp", domain: "local.")` | `NSLocalNetworkUsageDescription` | Browse does not need `NSBonjourServices`, advertise does |
| Bonjour advertise | `NWListener` with `service: .init(name: deviceId, type: "_kdeconnect._udp", domain: "local.", port: port)` | `NSBonjourServices = ["_kdeconnect._udp"]` | Instance name must be the device id |
| TLS with client cert | `NWProtocolTLS.Options` plus `sec_protocol_options_set_local_identity` | none | Identity comes from the Keychain |
| Peer cert pinning | `sec_protocol_options_set_verify_block` | none | Compare the peer cert fingerprint to the pinned one |
| Self-signed peer | custom verify block | none | macOS will not trust a self-signed cert by default |
| Incoming TCP listener | `NWListener` | none | Works with `LSUIElement=1`, keeps the process alive |
| Notification mirror | `UNUserNotificationCenter` | `UNUserNotificationCenter` usage description | `UNTextInputNotificationAction` gives inline reply |
| Remove a mirrored notification | `removeDeliveredNotifications(withIdentifiers:)` | none | Matches the phone's dismiss |
| Clipboard read | `NSPasteboard.general` with `changeCount` polling | none | macOS 26 adds an async `pasteboardItems` sequence |
| Clipboard write | `NSPasteboard.general.clearContents()` then `writeObjects` | none | Write text and images |
| Menu bar | `NSStatusItem` | none | Required, because `MenuBarExtra` cannot accept drag and drop |
| Drag and drop onto the menu bar | custom `NSView` in the status item with `registerForDraggedTypes([.fileURL])` | none | This is Bounce's signature trick |
| Launch at login | `SMAppService.mainApp.register()` | none | User can toggle it in System Settings |
| URL scheme | `CFBundleURLTypes` in Info.plist | none | For sending links from Safari |
| Finder Services | `NSServices` in Info.plist | none | "Send to phone" in the Finder context menu |
| Sandbox | `com.apple.security.network.client` and `network.server` | both | The sandbox forces an ephemeral port, which breaks the 1716 to 1764 range, so skip it |

### Entitlements and plist keys we need

```
NSLocalNetworkUsageDescription   "OsxConnect finds your phone on the local network."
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

## Open questions

- Does `NWBrowser` on macOS return the TXT record of a `_kdeconnect._udp` service, or must we resolve each result separately? Test: browse and print the TXT dictionary for the phone.
- Does `NWListener` with a Bonjour service work on macOS 26 without the multicast entitlement when the app is not sandboxed? Test: advertise and browse from the phone's perspective.
- Does a `UNTextInputNotificationAction` in a menu bar app deliver the reply to the app delegate, or does it need a window? Test: present one and click Reply.
- What is the exact `sec_protocol_options_set_verify_block` signature on macOS 26 for a client that both presents an identity and verifies a peer? Test: write the prototype.
