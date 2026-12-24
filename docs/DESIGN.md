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
divides itself in half, and the thread list can be dragged to another
width, so a thread list can be read without squeezing the conversation into
a column of scraps.

## Command map

| Action | Where it lives | Shortcut |
| --- | --- | --- |
| Pair Device | Device menu, Dashboard empty state, menu bar item | Command-N |
| Locate | Device menu, device card, device menu in the menu bar | Command-F |
| Ping | Device menu, device card, device menu in the menu bar | |
| Reconnect | Device menu, device card, device menu in the menu bar | |
| Features | Device menu, device card | Command-I |
| Use This Device | Device menu in the menu bar | |
| Send Clipboard | Device menu in the menu bar, Clipboard page | |
| Send Files | Device menu in the menu bar, Files page | |
| Open CKonnekt | Menu Bar Item | |
| Show Sidebar | View menu | Command-Control-S |
| Settings | CKonnekt menu | Command-, |

Every action on a page also lives in the menu bar. The menus are built
outside the observation of the model, so the phone state they show is
mirrored into a small observable object.

**The shortcuts live in the app's own menus, and nowhere else.** The menu
bar item lists every paired device, so a shortcut there would have no
single device to act on: Command-P would have to guess which phone to
ping. The Device menu names the device instead — **Ping Liberty X** — so
the command says what it does and the shortcut cannot land on the wrong
phone. Every shortcut is a key macOS leaves free for another meaning:
Command-N is a new device, Command-F finds the phone, Command-I shows
what it can do. Ping has no shortcut, because Command-P is Print on
macOS.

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
│ 📱  Sample Phone  Selected        [Locate]  ⓘ  Remove…  [ 82% ]│
│     Connected · Last seen just now                         │
└────────────────────────────────────────────────────────────┘
```

The device's name and its state are on the left, where the eye lands
first. The icon says what kind of device it is, so the words next to it do
not have to. The actions are on the right, in one row, and the battery is
the last of them. The last seen time sits under the state, because it is
the answer to "was it here a moment ago?".

The info symbol opens the Features sheet, which says what that device can
do. It is a symbol and not a word, because the name of the device needs the
room more than the entry does.

The card is one row and 68 points tall. It was two rows and 148 points,
which meant that a handful of devices filled the whole screen. The action
column keeps its width, so the Locate button, the Reconnect button and the
battery sit in the same place on every card, whatever the card holds. A
device without a ringer has no Locate action, and an offline device has a
Reconnect action instead, because the Mac does not keep trying a device it
cannot reach. The card says "Use" and "Remove..." rather than naming a
kind of device.

A name that is too long for the card is cut off with an ellipsis and is
shown in full in its tooltip. It never wraps into a column of single
letters. The window has a minimum width of 920 points for the same reason:
that is the width at which a card still holds a name, a state, a last-seen
time, two actions and a battery on one row.

One card, not a grid. A grid of tiles would make the phone one of many
things on the page. It is the one thing.

## The build

Which build is running is worth knowing while CKonnekt is being worked on,
and worth nothing to the people who use it. It is in Settings > Build: the
version always, and the commit, the build number, the configuration and the
time the build was made only in a development build.

It is not on the Dashboard. The Dashboard answers one question — is the
phone connected, how much battery does it have, what is syncing — and a
commit hash answers a different one. The Dashboard is the same page in
every build, and the runtime status sits directly under the device cards,
where it can be read.

## The Settings panels

The Settings window is cards, not a grouped list. Each tab is a set of
cards: a heading, a card with room inside it, and a line under the card
that says what the group means. The card is the same card the Dashboard
uses, so the app looks like one thing.

Inside a card, the name of the setting is on the left in the lighter
color, and the value or the control is beside it. The name column is the
same width in every row, so the values line up and the eye can run down
the column. The value is in the full ink, so it is the thing the eye
lands on: the number, the switch, the picker.

A grouped Form was tried and thrown out. It draws the name and the value
in the same ink, and it packs the rows tight against each other, so a
panel reads as a wall of text. A panel that a person reads once a month
should look like a small list of things.

Every card in a panel is the same width, all the way across the panel. A
card that hugs its content makes a panel look unfinished, and the cards of
one panel should not be of different widths.

The switch in a row is a small one. A full-size switch is taller than the
line of text beside it, so the row grows and the values stop lining up. A
small switch is the size of the text it stands on.

Measured with `tools/pixel.sh`, in light mode the name is #737373 and the
value is #232323 on a #E6E6E6 card: 3.8:1 and 12.6:1 against the card.
In dark mode the name is #A6A7AA and the value is #E1E1E2 on a #393D42
card: 4.6:1 and 8.4:1.

## The Features sheet

KDE Connect has a plugin page for every device: the plugins the phone has,
each with a switch that turns it off for that device. CKonnekt cannot do
that half, because the protocol has no packet that switches a plugin on the
phone. So the sheet says the other half, the half that is true: what the
phone has said that it has, and what to do when it does not.

The sheet hangs off the device card, and the entry is a small button with an
info symbol, not another word on the card. The name of the device is worth
more room than the entry is worth: a card that says "Sample Pho…" is worse
than a card with a symbol in it.

Every feature CKonnekt knows gets a row: Calls, Clipboard, Notifications,
Text messages, Contacts, Files, Phone files, Remote input, Media keys and
Locate the phone. The row says what the feature does, and the phone's answer
sits at the trailing edge: Advertised, Not advertised, or Waiting.

The word is written in the full ink and the mark beside it carries the
color, so the color is never the only thing that says what the state is.
Measured with `tools/pixel.sh`, the word is #232323 on a #E6E6E6 card in
light mode (12.6:1) and #E1E1E2 on a #393D42 card in dark mode (8.3:1). An
orange word on that card would have been 1.9:1, which is not readable.

"Advertised" is the word, and not "Ready", because that is what the phone
says. The capabilities in the identity packet are the plugins the phone's
app has, whether or not the person has switched one on and whether or not
the permission is given. A phone that has the Telephony plugin compiled in
advertises it even when it cannot send a call. So the sheet never says a
feature works; it says what the phone has, and the line under the card says
that a plugin that is off, or a permission that is missing, is on that list
too. The answer to "it stays empty" is on the phone, where the phone's own
settings are.

A feature the phone does not have says what to do about it: which plugin is
missing, and that a newer KDE Connect carries it. The advice names the
plugin the way the phone names it, so the person can look for it in the
phone's own settings.

## The conversation

The field for the next message is a rounded box with the emoji picker inside
it, at the trailing edge, the way Messages has it. The picker is the size of
the text it stands on, so the field is the height of one line and the picker
does not hang below the line. The box says that the field has the focus with
an accent-colored rim, because a plain text field has no ring of its own.

The send button is a circle with an arrow in it, the way Messages sends. It
stands on the same line as the field, and it keeps that line when a longer
text makes the field grow upwards.

The New Message sheet writes in the same field as the conversation: the same
rounded box, the same emoji picker inside it at the trailing edge, and the
same circle with an arrow as the send button. There is no second kind of
message field in the app, so the two places can never drift apart. The
field grows with the text, the way the one in the conversation grows, and the
emoji picker and the send button stand on the last line of it. The way out of
the sheet is the Cancel button in the trailing corner.

## The window

The window is 1100 by 720 when it opens, and it is never smaller than 920
by 480. The sidebar keeps 220 points, so the page has 700 points at the
smallest window. The Messages page puts its thread list and its
conversation side by side in those 700 points, because the columns need
580 of them. The Phone Files page does the same with its places and its
files, which need 480.

The two columns of the Messages page are the same width to begin with, so
the page is divided equally and neither column is the one that got the
leftovers. The line between them can be dragged, and the list can be made
narrower or wider. A wider list shows more of the preview and more of a
long name; a narrower one gives the conversation more room to read. The
list keeps at least 260 points and the conversation at least 320, so a
drag can never take a column away. The width that was dragged to is kept
between launches, the way the width of a list in Mail is.

The Phone Files page is split the same way. The places and the files share
the width, and the line between them can be dragged, so a folder with a
long name can have more room, or the files can have more of it. The places
keep at least 180 points and the files at least 300.

Both columns of both pages take the whole height of the page. A folder
with nothing in it shows an empty view, and that view must not take the
height away from the places beside it, or the places are cut off and the
page has a hole under it.

A window that is too narrow for a page is a window that shows the page
wrong. The minimum width is therefore the width at which every page is
right, not the smallest width a person can drag the window to.

## The device list

The pairing sheet lists the devices the search found. The list is 240
points tall, so five devices are read at a glance and a longer list
scrolls inside it.

The sheet searches the network when it opens, and "Scan for Devices"
searches it again on demand. A scan starts the browse afresh and sends the
identity packet again, so the search asks the network a new question
instead of waiting for the next announcement. A phone that was asleep when
the app started is found this way.

A failed search is the search's own news, and it lasts as long as the
search. A new scan forgets it, and a device that is seen again proves that
the search works. A link that fails is not a failed search: the device was
found, and the dashboard says that it is offline. The sheet therefore never
claims that it cannot look for devices on the network while it is showing
the devices it found.

When the search has failed and nothing was found, the sheet says so and
offers "Scan for Devices" again. It does not send the user to the Mac's
network settings. Those settings are about the Mac's own connection, and
they cannot find a device on the network; looking again is what finds one.

The devices that are not paired come first, under their own heading, because
they are the ones a phone would be paired with. The paired ones are listed
under theirs, so the list says what it is.

A network holds devices that are not the user's own. A row can be taken
out of the list with the button on it, and "Remove Unpaired Devices" does
the same for every unpaired device in one go. A device that was taken out
stays out, even after a restart, because it is still on the network and
would otherwise come straight back. The "Removed (N)" menu puts them back,
one at a time, and it can forget them for good, which is what a device that
is never coming back needs.

A removal is remembered only while the device is still on the network. One
that has left is forgotten, and the "Removed (N)" menu says so. This is
what keeps the list short: the devices that were here once do not pile up
in it, and a device that is gone for good needs no tombstone.

A device that is not paired is only a device that was on the network. When
it stops announcing itself, it is gone, and the list says so: after five
minutes without a sighting the device is taken off the list and its row is
taken out of the store. The menu bar counts what the list shows, so a
device that was taken out is not counted either.

The test suite advertises a peer on the real network, the way a phone
does, because the discovery path is what the test is about. That peer
announces itself with a reserved name, and the app does not list it.

## The clipboard history

The Clipboard page keeps the newest twenty things that were copied, on
either side. One thing is one row: a screenshot that is copied twice, or a
text that is written again and again, does not fill the list with copies of
itself. The newest row of a thing stays, and the older ones are taken away.

A picture is compared by its bytes, because the name of the file is only
there to name it and is different every time. The list is also tidied when
the app starts, so the copies that were made before the app knew this are
taken away too.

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
"Locate Device", "Ping Device", "Reconnect Device", "Send Files…" and
"SMS Messages…". The device travels with every command, so a command can
never land on another device by accident. A command that cannot work now
is greyed out, and says why in its tooltip.

A command the device can never carry out is not in its menu at all. A
computer has no ringer, so "Locate Device" is not in a computer's menu: a
menu that offers to do something impossible is a menu that asks the user
to try. A phone that has a ringer but is not connected keeps the command,
greyed out, because it can work as soon as the phone is back. "Reconnect
Device" is in every device's menu, a computer's included, and is greyed
out until the device is offline.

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
