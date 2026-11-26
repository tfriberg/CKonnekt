# Design plan

CKonnekt. How the app is put together, and why. The brief says what the
app does. This says how it is shaped.

## Archetype

A sidebar window plus a menu bar item.

The window is where the work happens: a source list on the left, one page on
the right. The menu bar item is the quick path. It opens the window, shows
the phone, and takes a file that was dropped on it.

The window is the app. The menu bar item is the shortcut. Neither one asks
for a login, and neither one talks to a server.

## Information architecture

Seven pages, one level deep. No folders, no tabs inside a page.

| Page | What it answers |
| --- | --- |
| Dashboard | Is the phone connected, how much battery does it have, what is syncing |
| Messages | What did my conversations say |
| Calls | Who called, and when |
| Notifications | What did my phone want to tell me |
| Clipboard | What did I copy, and what do I want on my phone |
| Files | What is moving, and what moved |
| Contacts | Who is in my phone book |

The Dashboard is the landing page. The other six are places people go to
read something. The order follows Bounce Connect, which puts the phone
first and the record of what happened next.

## Command map

| Action | Where it lives | Shortcut |
| --- | --- | --- |
| Pair Device | Device menu, Dashboard empty state | Command-F |
| Ring | Device menu, device card | |
| Open CKonnekt | Menu Bar Item | |
| Send Clipboard to Device | Menu Bar Item, Clipboard page | |
| Show Sidebar | View menu | Command-Control-S |
| Settings | CKonnekt menu | Command-, |

Every action on a page also lives in the menu bar. The menus are built
outside the observation of the model, so the phone state they show is
mirrored into a small observable object.

## Empty states

Every page says what will fill it, in one short line, and nothing else.

| Page | What it says |
| --- | --- |
| Dashboard | No device paired, with a Pair a Device button |
| Messages | Messages will appear here when received |
| Calls | Call history will appear here |
| Notifications | Notifications will appear here when received |
| Clipboard | Clipboard history will appear here |
| Files | Transfers will appear here |
| Contacts | Contacts will appear here |

The Dashboard's empty state has a button, because there is something to do
about it. The others do not, because there is nothing to do until the phone
sends something.

## Feeling

Calm. The app should never look like it is waiting for something.

It says what the phone is doing, in words, and gets out of the way. The
status is never a colour alone: "Connected", "Connecting..." and "Offline"
are words, so they read the same for everyone and survive a screenshot.

## The device card

One card at the top of the Dashboard, from the Bounce Connect reference.

```
┌──────────────────────────────────────────────┐
│  ┌────┐  Sample Phone                  [ 82% ] │
│  │ 📱 │  Connected                           │
│  └────┘                                       │
│                                               │
│  Last seen just now                 [  Ring  ] │
└──────────────────────────────────────────────┘
```

The device's name and its state are on the left, where the eye lands first.
The icon says what kind of device it is, so the words next to it do not
have to. The battery is a pill at the top right, because that is the number
people glance at. The last seen time and the Ring action sit under, in the
order they matter. A device without a ringer has no Ring action, and the
card says "Use" and "Remove..." rather than naming a kind of device.

One card, not a grid. A grid of tiles would make the phone one of many
things on the page. It is the one thing.

## Reference findings

From `/Applications/Bounce.app` on 2026-11-19:

- The navigation is Dashboard, Messages, Calls, Contacts, Notifications,
  Clipboard, Files, Settings. CKonnekt keeps the same order, and puts
  Contacts last because it is the least used.
- The empty states are short and factual: "Messages will appear here when
  received". CKonnekt uses the same shape on every page.
- The dashboard is a "DeviceCard" at the top, with battery, connection and
  the other phone facts in it.
