#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
set -u
here=${0:A:h}
root=${here:h}
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$root/Info.plist.in")
# A second instance binds the announce ports, and on macOS the new bind
# takes the arriving datagrams: the running app would go deaf until it is
# restarted (T-22). The test needs no running app, so quit the live one.
osascript -e 'quit app "CKonnekt"' >/dev/null 2>&1 || true
sleep 1
rm -rf "$HOME/Library/Saved Application State/$bundle_id.savedState"
store=/tmp/CKonnekt-self.store
rm -f $store $store-shm $store-wal $store.clipboard-freshness.json
APP_STORE=$store ~/Applications/CKonnekt.app/Contents/MacOS/CKonnekt --selftest
