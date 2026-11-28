# AGENTS.md

Notes for the agents working on this repository.

## What this is

CKonnekt is a native macOS client for KDE Connect, written in SwiftUI. It
runs on this Mac only, with a local SwiftData database and no server.

## The rule that matters most

**When the protocol or the security behaviour is in doubt, do what the
original KDE Connect clients do.**

The point of this app is the KDE Connect functionality with a macOS look and
feel. A behaviour that differs from the reference clients is a bug, even
when it looks safer or nicer.

The phone's own records are the truth about the protocol. Read them rather
than guessing:

- <https://github.com/KDE/kdeconnect-android>
- <https://github.com/KDE/kdeconnect-kde>

Do not copy code from those projects. They are GPL-3.0; this repository is
GPL-3.0 as well, but the implementation here is written from the protocol's
published shape and behaviour. Describe what a reference client does in
prose, and link to the source.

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
  new build. The build shows warnings; fix them.
- Unit tests: `swift test --scratch-path ~/Library/Developer/CKonnekt/test-build`.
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
- Every action has a menu bar item and a keyboard shortcut.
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

## Releasing

- Put the new version in `VERSION`, three parts, no prefix: `0.1.0`.
- Add the changes to `CHANGELOG.md`.
- The licence texts and the third-party notices have to be inside the app
  bundle. `build.sh` copies them; keep the list in `build.sh` in step with
  the dependencies.
