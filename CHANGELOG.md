# Changelog

All notable changes to CKonnekt are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [semantic versioning](https://semver.org/).

## [1.0.3] - 2026-12-25

### Added

- The app dresses for the seasons. Christmas brings a garland of fir and
  baubles hung over the top of the Dashboard — in front of the page, so the
  season never rearranges the layout — with a gingerbread ornament in the
  sidebar and a gingerbread heart in the empty state, from Dec 1 to Jan 6.
  New Year's Eve takes over on Dec 31 and Jan 1 with gold stars and sparks,
  one firework that blooms behind the Dashboard on the first draw after
  midnight, and a quiet *Happy New Year* beside the version label in the
  sidebar until noon. Easter paints eggs on a twig between Good Friday
  and Easter Monday and hides four eggs about the app — beside the
  Connected pill on a device card, in the sidebar footer, in a device
  card's corner and in the empty state; finding all four says so in the
  sidebar footer until the season ends. Midsummer raises birch leaves,
  a Dala horse and a maypole from Midsummer Eve to Midsummer Day. The
  dates follow the Mac's own calendar and are checked at launch, at every
  midnight and when the clock changes.
- A **Seasonal decorations** switch in Settings ▸ Appearance turns every
  seasonal surface off at once. It is on by default, and the choice is
  kept.
- The menu bar icon and the Dock icon take a seasonal mark while a season
  lasts. The menu bar icon stays a template, and the Dock icon is composed
  in memory only — the installed app bundle keeps its standard icon at all
  times, and the standard icons come back the moment the season ends or
  the switch is turned off.
- Seasonal motion respects Reduce Motion: the garland stands still, the
  firework is a still picture for its four seconds, and the Easter eggs
  do not wiggle. The decorations are hidden from VoiceOver except the four
  real egg buttons, which are labelled.
- `APP_SEASON=christmas|newyear|easter|midsummer|none` forces a theme for
  snapshots and tests, the way `APP_ACCENT` forces an accent, and
  `APP_REDUCE_MOTION=1` freezes the seasonal motion for a snapshot run.
- A build installed from a development branch says so in Settings > Build:
  the Source row names the branch and the commit it came from, and the
  build details stay visible for as long as the build is one someone is
  testing. A release made from `main` shows the version and the signature
  only.

## [1.0.2] - 2026-12-24

### Added

- Every paired device's menu in the menu bar item carries **Reconnect**
  now. It is there for phones and computers alike, and it is enabled while
  the device is offline, so a device that cannot be reached is tried again
  without opening the window or the Device menu. Pressing it runs the same
  Reconnect action as the device card: the announce socket and the search
  start over, the tries that were spent are given back, and the Mac dials
  the last known address.

### Changed

- The commands inside a device's menu in the menu bar item are named by
  their verb: **Use**, **Send Clipboard**, **Locate**, **Ping**,
  **Reconnect**, **Send Files…** and **SMS Messages…**. The device's name
  is already the menu's title, so repeating **Device** in every command
  said the same thing twice. Commands outside a device's menu, such as
  **Pair Device…**, keep their words because they name the device for the
  first time.

## [1.0.1] - 2026-12-19

### Fixed

- The phone could not reach a Mac that had been running for a while. The
  Mac held a link whose phone had wedged: the phone's kernel went on
  answering the TCP keepalive probes even though its app was gone, so the
  link looked healthy and the Mac never called the phone again. The call
  rule now matches the reference clients, which call a device they hear
  from whether or not a connection is in use — the connection whose
  handshake finished last is the one both sides keep. A phone that comes
  back is called again within seconds, and a wedged link is replaced by
  the next fresh handshake.
- A sighting at another address of the same phone — the other family, or
  the same address written in the mapped form — is told apart from the
  address the link is on, so a working connection is still not given up
  for a sighting it cannot be compared with.

### Changed

- The app opts out of App Nap and App Sleep: an
  `NSActivityUserInitiatedAllowingIdleSystemSleep` activity is held for
  the life of the app, and `NSAppSleepDisabled` is set in Info.plist, so
  the timers and sockets of the menu-bar-only state are never throttled.
  The hunt that led there, and what the real cause turned out to be, is
  written down in `docs/research/platform.md`.

## [1.0.0] - 2026-12-18

1.0 is not a feature milestone. It is the promise that what is here works on a
real stock Android phone: every story in `docs/STORIES.md` has been run
against one, and what is still missing is missing from the protocol rather
than from the app. The build is signed with the app's own **CKonnekt**
certificate and is **not notarised**, because notarisation needs a paid Apple
Developer Program membership. **Signing** in the README says what another Mac
asks the first time the app is opened.

### Added

- A ping works in both directions. The phone's Send ping action now shows a
  notification on the Mac, the way the stock desktop client does, and the Mac
  can ping the phone from the Device menu or from the menu bar. The Mac
  claimed it could send a ping before and never did. The Features sheet has a
  Ping row as well, so the phone's own answer to "can this phone ping?" is
  on the list.
- A text written while the phone is away waits for it. The bubble says it is
  waiting and can be taken out of the queue, and the text goes out by itself
  when the link comes back. The stock desktop client drops such a text, so
  this is the one place where CKonnekt is more careful than the reference.
- The Mac asks the phone for the conversation a text went to, and asks again
  while the text is on its way. The phone says nothing about a text it was
  asked to send, and the text in the phone's own message list is the only
  proof that it went out. A text that is on the phone's list is folded into
  the Mac's own bubble instead of showing as a second row.
- The Mac asks for the conversations that hold a text still waiting when the
  link comes back, and asks again while a text is on its way. An older text
  only comes back in the answer to a question about its own conversation, so
  without this a text that was actually sent could stay "Android status
  unavailable" for good. The stock desktop client does the same with its
  safety timer.
- The log says how many texts came in from the phone and how many of them are
  the phone's own copies of a text it sent, and it says when a text from the
  phone has the same text as a bubble that is still waiting. The texts
  themselves are never written to the log.
- The log now says which conversation a batch of texts belongs to, how many of
  the phone's rows are new to the Mac, and what became of the phone's own
  copies of a text it sent: how many matched a bubble, how many could not be
  told apart, and how many matched no bubble. A text that went missing can now
  be found without writing a single text to the log.

### Changed

- Reconnect does what it says now. The press binds the announce socket again
  and starts the search over before it dials the last known address, so a
  Mac that could announce itself but never hear a phone — the fault that made
  a restart the only way back onto the network — is healed by the press
  itself. The dial failure log carries the address and the port it tried.
- A text's state is one quiet word beside the time under its bubble: **sent**,
  **sending**, **waiting**, **not sent**, **unknown** or **draft**. The longer
  explanation moved into the tooltip and into VoiceOver, and the bubble's own
  menu carries **Send again**, **Try again** and **Do not send**, with a
  warning before a resend, because only the phone can deliver a duplicate.
- A drop carries files, not folders. The menu bar icon, the window and the
  Files page all ask one rule, so a folder is refused with a sentence that
  says folders are not sent, and a drop of more than 50 files is refused with
  one sentence as well. The Files page used to hand a folder to the send path
  and quietly do nothing. Sending a folder in one drop is R-009, for 1.1.
- The action that makes the phone ring is called **Locate** now, in the Device
  menu, on the device card, in the menu bar and in the Features sheet. The
  packet, the five-second cooldown and the rule that a computer is not located
  are the same as before. The name is the phone's own: KDE Connect calls the
  plugin Find my phone, and the phone answers a locate with a banner titled
  **Found it**, and that banner is what stops the sound. The old name said
  only that a sound comes out, and said nothing about how it stops.
- Locate has the keyboard shortcut Command-F, and Pair Device moved to
  Command-N. Command-F is what the action is for, and Command-N reads as
  adding a device.
- The Device menu says which phone a command acts on: **Locate Liberty X**,
  **Ping Liberty X**, **Reconnect Liberty X**. A shortcut in that menu cannot
  land on the wrong phone when two are paired, because the command names the
  phone.
- The menu bar item has no keyboard shortcuts at all. It lists every paired
  phone, so a shortcut there would have no single phone to act on.
- Ping has no keyboard shortcut. Command-P is Print on macOS, and the Mac
  should not take a key that every other app uses for something else.
- The runtime status on the Dashboard says one thing per line. It read like a
  manual: **Liberty X is connected. 1 device is paired; this one is
  selected.** is now **Liberty X is connected.**, and the same for the
  clipboard, the texts and the alerts.
- The Dashboard no longer explains which device new work goes to. The card
  above says which phone is selected, and the line under the heading said it
  again in a whole sentence.
- The Calls page says **Live incoming-call history** and nothing more. The
  sentence under it explained how the list is filled in, which is a detail
  for the manual and not for the page.
- The Messages page stands on the 4 pt grid. The window can be any width, so
  the page is rounded down to the grid and the few points that are left over
  stay empty. The send button was three points off the grid before.


- The Mac says what it can do. It told the phone that it could run commands
  on it and never did, so it does not say that any more. The README carries a
  table of the phone's plugins and what CKonnekt does with each one, so the
  gaps are written down instead of being waited for.
- A file that goes to the phone is read from the disk as it goes out, in
  pieces, so a large file no longer asks the Mac for its size in memory
  first. A file that turns out to be shorter than the size the phone was
  told fails the transfer, instead of leaving the phone waiting for bytes
  that never come.
- An alert that carries a conversation shows the conversation, not only the
  last message, and a group chat is named after the group. The phone sends
  the messages of a conversation as objects with a sender and a text; the
  Mac read them as plain strings and found none of them.
- An alert the phone calls silent is kept in the app and shown no popup.
  The phone sends the alerts it already had when the Mac asks for them with
  that flag, so a repeated alert never sounds again.
- A one-time code or a password in an alert is shown as the phone sent it,
  unless the user turns the hiding on in Settings. The stock clients show
  the text as it was received, and the phone decides what to hide: Android
  keeps a code out of sight while the phone is locked. The Mac's own hiding
  is now off to begin with, and the switch is still there for anyone who
  wants it.

### Fixed

- A text is never sent twice by the app. A text that was on the wire may have
  reached the phone, so the Mac does not send it again on its own word: the
  phone's own rows are the proof, and they are the only proof there is. When
  the phone comes back the Mac asks for the conversation the text went to, and
  a text the rows hold is confirmed and not sent twice. A text the rows do not
  hold waits for the user, because a missing row is not a proof that the phone
  never had the text: a text to the phone's own number comes back as an
  incoming row, and a phone may keep a message outside the database its rows
  come from. Only the user sends it again, with the warning that it can
  deliver a duplicate. Neither reference client sends a text twice — the stock
  desktop client has no queue and no retry, and the stock Android client sends
  the message once and never says that it did not get it.
- Seven texts were sent twice when the phone came back. The Mac had put a
  text that was on the wire back in the queue when the phone went away, and it
  sent every queued text again when the phone's rows came back without it. The
  text is never sent twice now; only a text that never left the Mac waits in
  the queue, and it goes out by itself when the phone is back.
- The Mac reaches a phone that has moved. A phone announces itself with a
  name, and the Mac kept that name only as a string it could print, so a
  phone whose address had changed was only ever dialled at the address it
  had left. The name is kept beside the address now, and the name is tried
  when the address cannot be reached, so the phone is found where it is now.
  The answer for a name that did not work is forgotten, so the next try asks
  the network again. The stock desktop client resolves the SRV target to a
  plain address and dials the address, and the stock Android client keeps the
  host name in its own resolver, so a name next to an address is what the
  reference clients do.
- The Mac stops asking the phone about a text it never answered. The open
  conversation was asked for again every ten seconds for as long as it held a
  text the phone had said nothing about. Another question about the same
  conversation cannot answer it — the phone has already said everything it will
  say — so the question was kept up for nothing. The conversation is asked for
  again while a text is on its way, and a text the phone never answered is
  asked for once more when the phone comes back. The stock desktop client does
  not poll for a status at all.
- Two texts with the same words are told apart. The stock protocol carries no
  id that says which of them the phone's own copy belongs to, so both were left
  waiting for an answer that could not come. The phone sends its rows newest
  first, so the newest row belongs to the newest attempt, and the older bubble
  keeps waiting for its own row.
- The phone is reached again when it comes back on a new address. The Mac held
  on to a connection that was no longer there, so it never called the phone at
  the address it had just been heard at, and the texts that waited for the
  phone stayed in the queue. The Mac now calls a phone it hears from, the way
  the reference clients do, at the plain address the broadcast carried. A
  connection that reaches an address the phone has left is given up, a call
  that is on its way to an old address is given up, and a phone that takes the
  socket and then says nothing is given up on after ten seconds, which is how
  long the stock Android client waits on the socket. The Mac also announces
  itself while one of its phones is away, so a phone that comes back can find
  it even when another phone is connected.
- The bytes that come with a notification, a shared file or a picture on the
  clipboard find the phone again when the network turns the first attempt
  down. The Mac asked for the phone's name every time, and a name the
  network cannot look up at that moment lost the picture. The Mac now uses
  the address the working link already has, the way the stock desktop client
  does, and tries again while the phone is still waiting for the bytes.
- A phone alert is shown once. The phone repeats the alerts in its shade
  every time the Mac asks for them, and every repeat used to sound a banner
  again and put the alert back the way it was. An alert that is already on
  screen is now recorded but not shown again, and what the user has read or
  revealed survives.
- The app no longer takes the CPU away from the rest of the Mac. The Mac
  announced itself on the network every thirty seconds, and a phone that
  hears the announcement opens a new connection. The new connection replaced
  the old one, and every replacement asked the phone for all of its
  conversations again, which is a hundred and twenty packets every thirty
  seconds. The Mac now stays quiet while a phone is connected, the way the
  stock clients do, and the conversations that arrive are put in the store
  in one go instead of one write per packet.
- A phone that is not on the network is looked up once and not twice. The
  Mac asked the network for the name of the phone and then asked the socket
  library for the same name, and a name the network does not know takes five
  seconds to say so. The answer is also kept for a moment, so a burst of
  tries costs one lookup.


## [0.2.0] - 2026-11-28

The second public build. The protocol surface is the one from 0.1.0; the
interface, the privacy of the log, and the name this Mac shows on the phone
are not.

### Added

- Every device card opens a Features sheet, which is CKonnekt's answer to
  KDE Connect's plugin page. It says what the phone has said that it can do,
  one row per feature, and what to do when the phone does not have it. The
  sheet is also in the Device menu, with the shortcut Command-I.

### Changed

- The name this Mac shows on the phone keeps the case the Mac shows it in.
  A Mac called "tiMac" announced itself as "timac", because the lower case
  domain name was used. A name the user writes is used as it was written,
  and it is put on the phone when the field is left, not only when Return
  is pressed.
- The switches in the Settings panels are small, so they stand on the line of
  text beside them and the values in a card keep lining up.
- Every card in a Settings panel is the same width, all the way across the
  panel. A card that hugged its content made a panel look unfinished.
- The field for the next message is a rounded box with the emoji picker
  inside it at the trailing edge, and the picker stands on the same line as
  the text. The send button is a circle with an arrow in it, the way
  Messages sends.
- The New Message sheet writes in the same field as the conversation: the
  same rounded box, the same emoji picker inside it at the trailing edge,
  and the same circle with an arrow as the send button. There is no second
  kind of message field in the app, so the two places cannot drift apart.
  The field grows with the text, the way the one in the conversation grows.
- The debug log lives in the app's own folder in Application Support
  instead of the shared temporary folder, is readable only by the user, is
  capped in size, and no longer records the contents of packets.
- Settings > General is shorter and reads better: fewer rows, shorter
  sentences, and a panel that fits on the screen without scrolling.
- Settings asks the system for the login item and the name of this Mac when
  the panel opens, not every time it draws.
- The build information moved from the Dashboard to Settings > Build. The
  Dashboard answers what the phone is doing; a commit hash answers a
  different question. The Dashboard is now the same page in every build,
  and the runtime status sits directly under the device cards. A release
  build shows the version only.
- The Settings panels are cards now, in the Dashboard's language. The name
  of a setting is on the left in the lighter color, the value or the
  control beside it in the full ink, and the values in a card line up. A
  grouped Form drew the name and the value in the same ink and packed the
  rows tight against each other, so a panel read as a wall of text.
- `build.sh` signs the app with a Developer ID certificate when there is
  one, and an Apple Development certificate when there is not.
- `build.sh` takes `--sign "identity"`, or `CKONNEKT_SIGN_IDENTITY`, when
  more than one certificate is on the Mac, and it fails the build when the
  signature does not take instead of leaving the app unsigned.
- `tools/setup-signing.sh` installs the Apple intermediate certificate that
  macOS needs to build a signing chain, and reports what is left to do.

### Fixed

- The warning about Notification Center names both certificates that make it
  work, instead of only the one for a development build.
- The Phone Files page no longer cuts the places off. The places and the
  files share the width of the page, the line between them can be dragged,
  and both columns take the whole height of the page whether the folder
  that is open has files in it or not.

## [0.1.0] - 2026-11-27

The first public build.

### Added

- Pairing with a KDE Connect phone over the local network, with the
  verification key the phone shows alongside its certificate fingerprint.
- Text messages, calls, contacts, notifications, clipboard, file transfer,
  battery and device state.
- Remote control of the Mac: pointer, scroll, clicks, presenter buttons,
  media keys and keyboard.
- A user-settable name for this Mac, shown on the phone.
- Per-device and app-wide switches for remote input, and a macOS
  Accessibility permission check for everything that touches the pointer or
  the keyboard.
- The local database, the credentials, the notification icons and the debug
  log are readable only by the user.

The release history is kept in this file. Tags are named `v<version>`.
