# AGENTS.md

Notes for the agents working on this repository.

## Where the skills live

The BAMA skill collection is not in this repository. It lives beside it:

    /Volumes/1TB/projects/bama

The skills used most here are:

- `/Volumes/1TB/projects/bama/skills/ship/build-and-verify/SKILL.md`
- `/Volumes/1TB/projects/bama/skills/ship/test-mac-app/SKILL.md`
- `/Volumes/1TB/projects/bama/skills/code/swift-swiftui/SKILL.md`

Read a skill before the work it covers, rather than guessing at its rules.

## Images in a prompt

A prompt may carry **at most 8 images**. Screenshots count towards that limit,
and a long session accumulates them.

- Capture screenshots to a file and read them in batches of at most 8.
- Keep only the newest batch in the conversation. Clear the earlier images
  before adding more.
- When a page needs more than 8 screenshots, split the review into several
  turns, one batch per turn.

## The phone

The live tests run against the user's own phone: KDE Connect for Android on
GrapheneOS. Its name and its device id are personal, so they are not written
here. Ask the user for them, or read them from the app's store.

Its address changes when it takes another network. The app keeps the address
from the last sighting in its store, so it can reach the phone even when the
phone's mDNS record has gone stale.

The phone's own records are the truth about the protocol. When a packet shape
is in doubt, read the Android client rather than guessing:

- <https://github.com/KDE/kdeconnect-android>

## Verifying

    ./build.sh --debug      # build and install to ~/Applications/CKonnekt.app
    tools/selftest.sh       # the in-app self-test, on a fresh store in /tmp
    swift test              # the unit tests
    tools/snap.sh           # a screenshot of every page, light and dark

A debug build writes what it sees to `/tmp/ckonnekt-debug.log`. A release
build does not, so use a debug build when a live test needs the log.

The phone has to be unlocked and KDE Connect open for the live tests.
