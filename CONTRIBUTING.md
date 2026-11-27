# Contributing

Thanks for helping out.

## Before you start

CKonnekt is an independent implementation of the KDE Connect protocol. The
protocol is the rule: when a question comes up about what the phone does,
read the reference clients instead of guessing. They are:

- <https://github.com/KDE/kdeconnect-android>
- <https://github.com/KDE/kdeconnect-kde>

If a change touches security behaviour, it has to match what those clients
do. A different behaviour is a bug, even when it looks safer.

## Getting set up

You need macOS 26 and Xcode 26 (or a Swift 6.2 toolchain).

```sh
git clone <your fork>
cd OsxConnect
swift build
./build.sh --debug
```

`build.sh` installs the app to `~/Applications/CKonnekt.app`.

## Signing your build

The app builds and runs without a certificate, signed ad hoc. macOS then
keeps the phone's alerts inside the app instead of Notification Center, so a
signed build is worth having while you work on it.

Two things are needed:

1. A certificate with its private key in your login keychain. Xcode makes
   one: **Settings → Accounts → Manage Certificates → + → Apple
   Development**. Free, and enough for your own Mac. **Developer ID
   Application** needs a paid Apple Developer Program membership, and it is
   the one to use for a build you share.
2. The Apple intermediate certificate that issued it. macOS builds no
   signing chain without it, and a Mac that has not signed anything for a
   while often carries only the retired ones. The symptom is an empty
   `security find-identity -v -p codesigning` and `codesign` saying
   `unable to build chain to self-signed root`.

`tools/setup-signing.sh` installs the intermediates that are missing:

```sh
tools/setup-signing.sh
```

`build.sh` picks the identity for you: Developer ID Application first, then
Apple Development, then ad hoc. Name one yourself when you have more than
one:

```sh
./build.sh --sign "Developer ID Application: Your Name (TEAMID)"
```

## The layout

- `Sources/CKonnekt/` — the app: windows, menus, views, the model.
- `Sources/CKonnektKit/` — the rules and the data, with no SwiftUI. The
  tests live in `Tests/CKonnektKitTests/`.
- `Sources/CKonnektDNS/` — a small C wrapper around the Bonjour API, so the
  app can advertise a port it already bound.
- `docs/` — the brief, the design notes, the glossary, the stories, and the
  research behind the protocol work.
- `tools/` — the scripts for building, testing, and taking screenshots.

There is no Xcode project. The package is the project.

## Making a change

1. Branch from `main`.
2. Make the change, and keep the existing style: the comments explain the
   why, not the what, and they are written for a person reading the file
   later.
3. Add a test for every rule you add, in `Tests/CKonnektKitTests/`.
4. Add a check to `Sources/CKonnekt/SelfTest.swift` for every story with
   logic in it. The self-test runs the app's real functions.
5. Run the checks:

   ```sh
   swift build
   swift test
   ./build.sh --debug
   tools/selftest.sh
   tools/snap.sh
   tools/grid-lint.sh
   ```

6. Look at the light and dark snapshots before you commit. A change is done
   when the build has no errors, the tests pass, the grid checks pass, and
   you looked at the screenshots.

Never test against the real database in
`~/Library/Application Support/CKonnekt/`. The self-test and the snapshots
want `APP_STORE` set to a file in a temporary folder.

## Commit messages

One change per commit, and a message that says what a person can now do:

```
Let the user rename this Mac, and show the new name on the phone
```

## Pull requests

- Explain what changed and why.
- Say how you tested it.
- Keep the pull request focused. Unrelated changes make the review harder.
- If the change touches the protocol, say which reference client you
  checked it against.

## Licence

By contributing you agree that your contribution is licensed under the GNU
General Public License, version 3 or later, the same as the rest of the
project. See `LICENSE`.

Please read `CODE_OF_CONDUCT.md` before taking part.
