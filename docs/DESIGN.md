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

The Dashboard scrolls the whole detail panel, so a long device list is
reached by scrolling and nothing runs past the side. The Messages page
gives its thread list 260 to 420 points, and the conversation takes the
rest, so a thread list can be read without squeezing the conversation into
a column of scraps.

## Command map

| Action | Where it lives | Shortcut |
| --- | --- | --- |
| Pair Device | Device menu, Dashboard empty state | Command-F |
| Ring | Device menu, device card, device menu in the menu bar | |
| Reconnect | Device menu, device card | |
| Use This Device | Device menu in the menu bar | |
| Send Clipboard | Device menu in the menu bar, Clipboard page | |
| Send Files | Device menu in the menu bar, Files page | |
| Open CKonnekt | Menu Bar Item | |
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
┌────────────────────────────────────────────────────────────┐
│ 📱  Sample Phone  Selected           [Ring]  Remove…  [ 82% ]│
│     Connected · Last seen just now                         │
└────────────────────────────────────────────────────────────┘
```

The device's name and its state are on the left, where the eye lands
first. The icon says what kind of device it is, so the words next to it do
not have to. The actions are on the right, in one row, and the battery is
the last of them. The last seen time sits under the state, because it is
the answer to "was it here a moment ago?".

The card is one row and 68 points tall. It was two rows and 148 points,
which meant that a handful of devices filled the whole screen. The action
column keeps its width, so the Ring button, the Reconnect button and the
battery sit in the same place on every card, whatever the card holds. A
device without a ringer has no Ring action, and an offline device has a
Reconnect action instead, because the Mac does not keep trying a device it
cannot reach. The card says "Use" and "Remove..." rather than naming a
kind of device.

One card, not a grid. A grid of tiles would make the phone one of many
things on the page. It is the one thing.

## The device list

The pairing sheet lists the devices the search found. The list is 240
points tall, so five devices are read at a glance and a longer list
scrolls inside it.

A network holds devices that are not the user's own. A row can be taken
out of the list with the button on it, and "Remove Unpaired Devices" does
the same for every unpaired device in one go. A device that was taken out
stays out, even after a restart, because it is still on the network and
would otherwise come straight back. The "Removed (N)" menu puts them back,
one at a time.

## The menu bar

The menu bar item is the quick path, and its menu is shaped like KDE
Connect's:

```
Open CKonnekt
─────────────
Sample Phone          ▸
Sample Desktop        ▸
─────────────
Quit CKonnekt
```

Every paired device has a menu of its own, with the commands that act on
it: the battery, the state, "Use This Device", "Send Clipboard",
"Ring Device", "Send Files…" and "SMS Messages…". The device travels with
every command, so a command can never land on another device by accident.
A command that cannot work now is greyed out, and says why in its tooltip.

The menu is an AppKit menu rather than a SwiftUI menu bar extra, because
the icon has to take a file drop. It is built when it opens, so the state
it shows is the state of that moment.

## Reference findings

From `/Applications/Bounce.app` on 2026-11-19:

- The navigation is Dashboard, Messages, Calls, Contacts, Notifications,
  Clipboard, Files, Settings. CKonnekt keeps the same order, and puts
  Contacts last because it is the least used.
- The empty states are short and factual: "Messages will appear here when
  received". CKonnekt uses the same shape on every page.
- The dashboard is a "DeviceCard" at the top, with battery, connection and
  the other phone facts in it.
