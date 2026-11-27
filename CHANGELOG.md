# Changelog

All notable changes to CKonnekt are recorded here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [semantic versioning](https://semver.org/).

## [Unreleased]

### Changed

- The debug log lives in the app's own folder in Application Support
  instead of the shared temporary folder, is readable only by the user, is
  capped in size, and no longer records the contents of packets.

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
