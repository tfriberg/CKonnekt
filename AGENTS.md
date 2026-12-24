# AGENTS.md

Notes for the agents working on this repository.

## What this is

CKonnekt is a native macOS client for KDE Connect, written in SwiftUI. It
runs on this Mac only, with a local SwiftData database and no server.

## The rule that matters most

**When in doubt, check how the original KDE Connect clients do it. Do not
guess, and do not invent.**

This is a standing rule for every session in this repository. The user does
not need to repeat it. Whenever the protocol, the security behaviour, or
what a phone is expected to do is in doubt, read the reference clients
before deciding anything:

- <https://github.com/KDE/kdeconnect-android> — the phone.
- <https://github.com/KDE/kdeconnect-kde> — the desktop.

Read a file rather than the whole repository. The raw form works and needs
nothing but a fetch:

    https://raw.githubusercontent.com/KDE/kdeconnect-android/master/src/main/java/org/kde/kdeconnect/<path>
    https://raw.githubusercontent.com/KDE/kdeconnect-kde/master/<path>

Do not copy code from those projects. They are GPL-3.0; this repository is
GPL-3.0 as well, but the implementation here is written from the protocol's
published shape and behaviour. Describe what a reference client does in
prose, and link to the source.

### What the rule means in practice

- **A behaviour that differs from the reference clients is a bug**, even when
  it looks safer or nicer. The point of this app is the KDE Connect
  functionality with a macOS look and feel.
- **Do not invent protocol behaviour.** No new packet type, no new field, no
  heartbeat, no probe, unless a reference client has one. If the reference
  has no answer, the honest move is to say what is unknown, not to make one
  up and ship it as fact.
- **Do not quietly "improve" on the reference.** When CKonnekt deliberately
  differs, write down why in the story and in `docs/research/protocol.md`, so
  the next reader can tell a decision from an accident.
- **The reference's evidence model is the model.** For example: a text that
  left the Mac is proven sent only by the phone's own row for it. There is no
  delivery receipt in KDE Connect, and no client has one.
- **Write down what was learned.** Every live test and every reading of the
  reference belongs in `docs/LIVE-TEST-RESULTS.md` or
  `docs/research/protocol.md`, so the next session starts from the facts
  instead of from the log again.

### Reference facts already settled

Do not spend a session re-deriving these. They were read in the reference
sources and are recorded in `docs/research/protocol.md`.

- **Dead-peer detection is TCP keepalive only.** `kdeconnect-kde` sets
  `TCP_KEEPIDLE` 30 s, `TCP_KEEPINTVL` 10 s, `TCP_KEEPCNT` 3, and says
  "Detect dead connections in ~60s" (`core/backends/lan/lanlinkprovider.cpp`).
  CKonnekt uses the same three numbers. Do not tighten them without a reason
  that is written down.
- **There is no `kdeconnect.battery.request` packet** — verified in
  `plugins/battery/BatteryPlugin.kt` and `batteryplugin.cpp`. The battery
  report is pushed, so it cannot be a heartbeat.
- **`kdeconnect.notification.request` is not a heartbeat.** The Android
  plugin answers only when the phone actually has notifications
  (`sendCurrentNotifications` in `plugins/notifications/NotificationsPlugin.kt`).
- **Ping is one-way.** `kdeconnect.ping` makes the *receiver* show a ping
  (`plugins/ping/PingPlugin.kt`); the sender shows nothing, and Android never
  mirrors its own package's notifications. The Mac therefore never mirrors
  the phone's own ping, and a ping is not a round trip that can be used as a
  probe.
- **The desktop client dials an address, never a name.** Its mDNS wrapper
  resolves the SRV target to a plain address — "We can use the IP to connect
  so we don't need to store the '<hostname>.local.' address" — and prefers
  IPv4, then link-local IPv6 (`core/backends/lan/mdnsh_wrapper.cpp`). The
  Avahi path does the same (`core/backends/avahi/avahidiscovery.cpp`).
- **Every sighting is dialled at the address it was heard at**, rate limited
  per device (`LanLinkProvider::deviceDiscovered`). There is no rule that
  keeps an older address over a newer one.
- **The phone keeps the host name of the device it heard** (`MdnsDiscovery`,
  `NsdResolveQueue`) and resolves it when it needs the address. The desktop
  client resolves the name to a plain address and throws the name away. CKonnekt
  keeps both: the address first, the name second, and the name is resolved
  when it is tried.
- **A failed connect is answered with the identity datagram**, so the peer can
  call back (`LanLinkProvider::recoverConnectionError`).
- **The desktop client has no delivery receipt and no outgoing queue.** It
  writes the packet and waits for the phone's own row to come back. CKonnekt
  draws the bubble at once and keeps a queue of its own; that is a
  deliberate difference, and it is written down in S-008.

## Layout

- `Sources/CKonnekt/` the app. `App.swift` has the window, the menus, and the
  database location.
- `Sources/CKonnektKit/` rules and data logic with no SwiftUI. The tests are
  in `Tests/CKonnektKitTests/`.
- `Sources/CKonnektDNS/` a small C wrapper around the Bonjour API, so the
  app can advertise a port it already bound.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/CKonnekt.app`.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG
  layers), and `Icon/menubar_icon.svg` the menu bar icon. `build.sh` compiles
  the app icon with `tools/make_icon.sh` and copies both icons into the app;
  `tools/icon_review.sh` renders every app-icon look into one PNG.
- `docs/` the brief, the design plan, the glossary, the stories, and the
  research behind the protocol work.
- `VERSION` the one place the version lives. `build.sh` reads it and writes
  it into the app's `Info.plist`.

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the
  new build. Add `--arch arm64`, `--arch x86_64` or `--arch universal` to
  build another architecture or both. The build shows warnings; fix them.
- Unit tests: `swift test --scratch-path ~/Library/Developer/CKonnekt/test-build`.
- A push runs the unit tests by itself, through `tools/pre-push.sh`. Install
  it once per clone with `ln -sf ../../tools/pre-push.sh .git/hooks/pre-push`.
  `PUSH_FULL=1 git push` also builds the app and runs the self-test;
  `SKIP_TESTS=1 git push` is for a push that touches no code. Nothing else
  runs the tests: the origin is Forgejo without a workflow runner, and
  `.github/workflows/ci.yml` needs a GitHub remote this clone does not have.
- The tests and the self-test have different jobs, and neither should repeat
  the other. A unit test pins a rule in `CKonnektKit` without a store; the
  self-test proves the app is wired to that rule on a real store. When both
  could check the same thing, the rule belongs in the unit test and the
  wiring in the self-test.
- Prose is not behaviour. The words a user reads are written down once, in
  the test named for the vocabulary (`SmsDelivery` has one), and the rest of
  the tests ask what the app does. Do not assert the same sentence in a unit
  test, the self-test, and the docs. Leave no code that only a test calls.
- Self-test (the app's real functions on a throwaway store): `tools/selftest.sh`.
  Exit 0 when every check passes. Add a check for every story with logic in
  `SelfTest.swift`.
- After every UI change, take snapshots with sample data and look at them:
  `tools/snap.sh`.
  It writes `/tmp/CKonnekt-shots/<page>-light.png` and `-dark.png` for every
  sidebar page, and `settings-<tab>-light.png` and `-dark.png` for every
  Settings tab, then quits. `APP_SNAPSHOT_PAGES=all,settings tools/snap.sh`
  limits the pages.
  For a panel, sheet, or popover, add a capture to `Snapshot.swift` like the
  Settings loop.
- **Look at the snapshots as text, never as pictures.** The provider accepts at
  most 8 images in one prompt, and reading a PNG into the model is what has
  stopped work fourteen times. Judge a snapshot with local Vision OCR and the
  layout probes — `tools/ocr.sh <png>` prints the text on the image (add
  `--rect x,y,w,h` to read one part of it), `tools/pixel.sh <png> [x y w h]`
  prints the colors and the contrast in it, and the `*-layout.json` files
  carry the measured geometry. Never open a `.png` or `.jpg` with the
  `read` tool, and never attach one to a thread or prompt.
- Snapshots, seed data, and the self-test refuse to run without `APP_STORE`
  in /tmp.
- Never test against the real database in `~/Library/Application Support/CKonnekt/`.
- **Never run the self-test, the unit tests, or a second instance of the app
  while the live app is connected to the phone.** A second network stack can
  bind the same wildcard UDP port the live app listens on, and on macOS the
  new bind silently takes the arriving datagrams; the running app can then
  announce itself but never hears a phone again until it is restarted. Quit
  the app first (the tests and the self-test need no running app), and
  launch the app afterwards. Found the hard way on 2026-12-09 — the run is
  written up in `docs/LIVE-TEST-RESULTS.md` under T-22.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/CKonnekt-shots/*-layout.json`. Both print PASS.
- A change is done when the build has no errors, the tests pass, the grid
  checks pass, and you looked at the light and dark snapshots.

## Design rules

- Use Apple's controls and system styles. Only the accent color is custom:
  `UI/Theme.swift` (`ThemeStore.defaultID`). People change it, and light or
  dark mode, in Settings > Appearance.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored
  text), and `Palette.onAccent` (text on an accent fill). Never hard-code
  colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom
  pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus
  ring or selected text on open), `.fitsContent()` on sheets and Settings tabs
  (no scroll bar with nothing to scroll). System scroll bars. Both in
  `UI/WindowBehavior.swift`.
- Settings: one tab per topic in `SettingsView.swift`. A tab is a set of
  cards, not a grouped Form: `SettingsSection` for a group, `SettingsRow`
  for a name and its value, `SettingsSwitch` for a switch, all in
  `UI/SettingsStyle.swift`. The name is in the lighter color on the left,
  the value or the control in the full ink beside it, and the values in a
  card line up. Add a case to `SettingsTab` for a new tab.
- The Features sheet (`Sources/CKonnekt/Device/`) says what the phone has
  advertised, not what works. The capabilities in the identity packet are
  the plugins the phone's app has, whether or not one is switched on and
  whether or not the permission is given. Never call a feature ready
  because the phone advertised it.
- Window chrome (title bar, toolbar, sidebar, menus, sheets) stays system.
  Buttons use system styles, like `.borderedProminent`.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed
  grays or white for text.
- Every action has a menu bar item and a keyboard shortcut. The shortcut
  lives in the app's own menus, never in the menu bar item: that menu lists
  every paired device, so a shortcut there would have no single device to
  act on. A command in the Device menu names the device it acts on
  (**Ping Liberty X**), and a shortcut is only given to a key macOS leaves
  free for another meaning.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Liquid Glass belongs to floating controls only, never to content.

## Privacy rules

These are not style choices. They are the reason the app is safe to leave
running on a Mac that other people use.

- **Never log a packet body.** The log says what kind of packet came in and
  went out, and nothing more. A packet body holds messages, notifications,
  clipboard text and passwords.
- **Never write anything to a shared temporary folder.** `/tmp` is readable
  by every account on the machine. The debug log belongs in the app's own
  folder in Application Support, at `0600`, in a folder at `0700`.
- **Everything the app stores is private.** The database, the credentials,
  the notification icons and the clipboard freshness file use
  `FilePrivacy`. Use it rather than writing a file and setting the mode
  afterwards.
- **Keep the debug log small.** It rotates at two megabytes and keeps one
  old file.

## Git

- Commit after each working change, with a message that says what the user
  can now do.
- Never commit a database, a store, a log, a screenshot of real data, or a
  build product. `docs/screens/` is ignored for that reason.
- The licence is GPL-3.0. A change to a copied licence text, or to the
  third-party notices, needs a look from the maintainer.

## Workflow

- Every piece of future work — a feature, an improvement, a bug — starts as
  an issue on the Forgejo repo (`tfriberg/CKonnekt`).
- A branch is created from `main` when work on the issue starts, named after
  the issue: `fix/<issue-slug>` or `feat/<issue-slug>`.
- Every update to the app or the menu bar goes on a new branch pushed to
  Forgejo, then a pull request. Never push those changes straight to
  `main`. Leave the branch and the pull request open for the user to try
  and review.
- **Ask the user for approval before merging the pull request, and wait.**
  Merge, tag, and release only after the user says they are happy. Once
  approved, the merge results in a new release: bump `VERSION`, write the
  changelog, tag, build the DMG, publish the Forgejo release.
- Publishing anything to GitHub — code, branches, releases — happens only
  when the user says so explicitly, every time.

## Releasing

- Put the new version in `VERSION`, three parts, no prefix: `1.0.1`.
- Add the changes to `CHANGELOG.md`.
- The Forgejo release page is the changelog for the release: its notes are
  the matching `CHANGELOG.md` section, and nothing else. There is no
  boilerplate text; `docs/RELEASE-NOTES.md` is retired.
- The licence texts and the third-party notices have to be inside the app
  bundle. `build.sh` copies them; keep the list in `build.sh` in step with
  the dependencies.
- Build the release app with `./build.sh` (add `--arch universal` for an
  app that runs natively on both architectures), make the disk image with
  `tools/make-dmg.sh` (it writes
  `~/Library/Developer/CKonnekt/releases/CKonnekt-<version>-<arch>.dmg`,
  where `<arch>` is `x86_64`, `arm64` or `universal`), and create the
  Forgejo release for the tag with the changelog section as its notes and
  the DMG attached. Forgejo adds the source `.zip` and `.tar.gz` itself;
  a tag without a release has no archive links and no download on the
  releases page.
- The Forgejo API token for releases lives in the login Keychain, under the
  service `forgejo-jens` and account `jens`:
  `security find-generic-password -s forgejo-jens -a jens -w`. Read it into
  a shell variable and use it from there; never print it, never write it to
  a file.
