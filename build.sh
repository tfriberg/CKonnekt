#!/bin/zsh
# Builds CKonnekt and installs it to ~/Applications/CKonnekt.app.
# Build products live in ~/Library/Developer/CKonnekt, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
set -euo pipefail
here=${0:A:h}
name="CKonnekt"
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$here/Info.plist.in")
[[ -n "$bundle_id" ]] || { echo "build failed: missing CFBundleIdentifier"; exit 1; }
scratch="$HOME/Library/Developer/$name/build"
config=release
[[ " $* " == *" --debug "* ]] && config=debug
# A nanosecond build number keeps two builds in the same second distinct.
# It lives in a custom Info.plist key because CFBundleVersion has Apple's
# short three-part format. The bundle version itself stays valid for tools
# that parse it as a version rather than as an opaque identifier.
zmodload zsh/datetime
build_number=${EPOCHREALTIME/./}
# The version lives in one place: the VERSION file. Everything else reads it.
version_file="$here/VERSION"
[[ -f "$version_file" ]] || { echo "build failed: missing VERSION"; exit 1; }
bundle_version=$(tr -d '[:space:]' < "$version_file")
[[ -n "$bundle_version" ]] || { echo "build failed: empty VERSION"; exit 1; }
[[ "$bundle_version" =~ '^[0-9]{1,4}(\.[0-9]{1,2}){0,2}$' ]] || {
  echo "build failed: invalid VERSION"
  exit 1
}
[[ "$build_number" == <-> ]] || { echo "build failed: invalid nanosecond build number"; exit 1; }
[[ ${#build_number} -ge 19 ]] || { echo "build failed: build number is not nanosecond precision"; exit 1; }
commit=$(git -C "$here" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)

# Sign with a certificate when there is one.
#
# A Developer ID certificate is the one to use for a build that is shared: it
# is trusted on other Macs, and it is what makes macOS deliver the phone's
# alerts to Notification Center. An Apple Development certificate does the
# same on this Mac. Without either, the app is signed ad hoc, and macOS
# keeps its alerts out of Notification Center.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)
fi
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

build_log=$(mktemp)
build_ok=1
swift build -c "$config" --package-path "$here" --scratch-path "$scratch" > "$build_log" 2>&1 || build_ok=0
grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
rm -f "$build_log"
[[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error" | head -20
  exit 1
fi

# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns,
# rebuilt when it changed.
app_icon="$here/Icon/AppIcon.icon"
menu_icon="$here/Icon/menubar_icon.svg"
[[ -d "$app_icon" ]] || { echo "build failed: missing $app_icon"; exit 1; }
[[ -f "$menu_icon" ]] || { echo "build failed: missing $menu_icon"; exit 1; }
car="$here/Resources/Assets.car"
if [[ ! -f "$car" || ! -f "$here/Resources/AppIcon.icns" || -n "$(find "$app_icon" -newer "$car" | head -1)" ]]; then
  "$here/tools/make_icon.sh"
fi

# The dirty marker covers every input that can change the installed app,
# including resolved dependencies, resources, icons, and build tools. The
# preserved screenshots and exported icon PNGs are not build inputs. Tests
# and developer-only tools do not change the installed app either.
build_inputs=(
  Sources
  Resources
  Icon/AppIcon.icon
  Icon/menubar_icon.svg
  tools/make_icon.sh
  build.sh
  Info.plist.in
  VERSION
  LICENSE
  NOTICE
  THIRD_PARTY_NOTICES.md
  Package.swift
  Package.resolved
)
dirty=false
if [[ -n "$(git -C "$here" status --porcelain --untracked-files=all -- \
    "${build_inputs[@]}" 2>/dev/null)" ]]; then
  dirty=true
fi
# The build time is taken after compilation and resource generation, not
# when the script happened to start.
build_date=$(date -u +%Y-%m-%dT%H:%M:%SZ)

app="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
signing=adhoc
case "$identity" in
  "Developer ID Application:"*) signing=developer-id ;;
  "Apple Development:"*) signing=apple-development ;;
esac
sed -e "s/__BUNDLE_VERSION__/$bundle_version/" \
    -e "s/__SHORT_VERSION__/$bundle_version/" \
    -e "s/__BUILD_NUMBER__/$build_number/" \
    -e "s/__COMMIT__/$commit/" \
    -e "s/__DIRTY__/$dirty/" \
    -e "s/__CONFIGURATION__/$config/" \
    -e "s/__BUILD_DATE__/$build_date/" \
    -e "s/__SIGNING__/$signing/" \
    "$here/Info.plist.in" > "$app/Contents/Info.plist"
cp -X "$car" "$here/Resources/AppIcon.icns" "$menu_icon" "$app/Contents/Resources/"
# The licences travel with the app. A GPL program has to give the licence
# to the people who get the binary, and the third-party terms have to come
# along too.
mkdir -p "$app/Contents/Resources/Licenses"
cp "$here/LICENSE" "$here/NOTICE" "$app/Contents/Resources/Licenses/"
cp "$here/THIRD_PARTY_NOTICES.md" "$app/Contents/Resources/Licenses/THIRD_PARTY_NOTICES.md"
cp "$here/Resources/Licenses/"*.txt "$app/Contents/Resources/Licenses/"
xattr -cr "$app"
if [[ "$identity" == "-" ]]; then
  # An ad-hoc signature has no identity of its own. Give it a stable
  # designated requirement so macOS can keep permission decisions when the
  # app is rebuilt.
  codesign --force --sign - \
    --requirements "=designated => identifier \"$bundle_id\"" \
    "$app" 2>&1 | grep -v "replacing existing signature" || true
else
  codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
fi
echo "installed $app (signed: ${identity})"
if [[ "$identity" == "-" ]]; then
  echo "warning: no Developer ID or Apple Development certificate was found; the app is signed ad hoc and Notification Center is blocked for it"
fi

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
