#!/bin/zsh
# Makes a disk image of the installed app, ready to attach to a release.
#
# Usage: tools/make-dmg.sh [output.dmg]
#
# The app is read from ~/Applications/CKonnekt.app, or from the path in
# CKONNEKT_APP. The version comes from the app's Info.plist, so the image
# always matches the build inside it. The image holds CKonnekt.app, an
# Applications shortcut, and a short note about the first launch of a
# self-signed build on another Mac.
set -euo pipefail
here=${0:A:h}
app="${CKONNEKT_APP:-$HOME/Applications/CKonnekt.app}"
[[ -d "$app" ]] || { echo "dmg failed: no app at $app"; exit 1; }
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
  "$app/Contents/Info.plist" 2>/dev/null || true)
[[ -n "$version" ]] || { echo "dmg failed: the app has no version"; exit 1; }
binary="$app/Contents/MacOS/CKonnekt"
[[ -x "$binary" ]] || { echo "dmg failed: no app binary at $binary"; exit 1; }
archs=$(lipo -archs "$binary" 2>/dev/null) || { echo "dmg failed: cannot read architectures of $binary"; exit 1; }
case "$archs" in
  x86_64) arch=x86_64 ;;
  arm64) arch=arm64 ;;
  "x86_64 arm64"|"arm64 x86_64") arch=universal ;;
  *) echo "dmg failed: unexpected architectures '$archs'"; exit 1 ;;
esac
out="${1:-$HOME/Library/Developer/CKonnekt/releases/CKonnekt-$version-$arch.dmg}"
mkdir -p "${out:h}"
work=$(mktemp -d "${TMPDIR:-/tmp}/ckonnekt-dmg.XXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/CKonnekt"
mkdir -p "$stage"
ditto "$app" "$stage/CKonnekt.app"
ln -s /Applications "$stage/Applications"
cat > "$stage/Read Me.txt" <<'EOF'
CKonnekt is a macOS client for KDE Connect.

Drag CKonnekt to the Applications folder, then open it.

This build is signed with the project's own CKonnekt certificate and is not
notarised. On a Mac other than the one that built it, the first launch asks
you to approve the app by hand: System Settings > Privacy & Security >
Open Anyway. Nothing about the app changes after that; only the first launch
does.

The app talks only to phones on the local network and keeps its database and
log in your Application Support folder.
EOF
rm -f "$out"
hdiutil create -volname "CKonnekt $version" -srcfolder "$stage" \
  -ov -format UDZO "$out" >/dev/null
echo "wrote $out"
