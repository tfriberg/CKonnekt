#!/bin/zsh
# Snapshots of every page in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=all,settings tools/snap.sh
#        APP_SNAPSHOT_SIZE=760x480 tools/snap.sh   another window size
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
set -u
here=${0:A:h}
root=${here:h}
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$root/Info.plist.in")
app=~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt
store=/tmp/CKonnekt-test.store
# APP_SNAPSHOT_DIR puts a seasonal run in its own folder.
shots=${APP_SNAPSHOT_DIR:-/tmp/CKonnekt-shots}
# The window size a run is judged at. Without it the launch restores whatever
# frame the last run left behind, and the layout probes would compare shots
# taken at different widths. 943x687 is the size the design checks pass at.
size=${APP_SNAPSHOT_SIZE:-943x687}
# A second instance binds the announce ports, and on macOS the new bind
# takes the arriving datagrams: the running app would go deaf until it is
# restarted (T-22). A snapshot run is a test instance, so quit the live app.
osascript -e 'quit app "CKonnekt"' >/dev/null 2>&1 || true
sleep 1
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf "$HOME/Library/Saved Application State/$bundle_id.savedState"
# Seed data only fills an empty store, so start from nothing.
rm -f $store $store-shm $store-wal $store.clipboard-freshness.json
rm -rf $shots
APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$shots APP_SNAPSHOT_SIZE=$size $app "$@"
