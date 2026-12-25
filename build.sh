#!/bin/zsh
# Builds CKonnekt and installs it to ~/Applications/CKonnekt.app.
# Build products live in ~/Library/Developer/CKonnekt, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build for this Mac, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#        ./build.sh --arch arm64|x86_64|universal
#                              build another architecture, or both in one app
#        ./build.sh --sign "Developer ID Application: Name (TEAMID)"
#                              sign with that identity, not the one we pick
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
# The branch the build was made from, so a build installed for testing says
# which line it came from. A detached head has no branch name of its own.
branch=$(git -C "$here" branch --show-current 2>/dev/null)
[[ -n "$branch" ]] || branch=unknown
# A & in the name would end the sed replacement with the whole match.
branch=${branch//&/\\&}

# Sign with a certificate when there is one.
#
# A Developer ID certificate is the one to use for a build that is shared: it
# is trusted on other Macs, and it is what makes macOS deliver the phone's
# alerts to Notification Center. A certificate named CKonnekt, made by
# tools/make-self-signed-cert.sh, does the same on this Mac: macOS accepts
# the signature, so the alerts arrive, and no paid Apple Developer Program
# membership is needed. An Apple Development certificate does the same on
# this Mac. Without any of them, the app is signed ad hoc, and macOS keeps
# its alerts out of Notification Center.
#
# The identity can be picked for you, or named. A name is what
# `security find-identity -v -p codesigning` prints; the SHA-1 hash of a
# certificate works too.
#
#   ./build.sh
#   ./build.sh --sign "Developer ID Application: Name (TEAMID)"
#   CKONNEKT_SIGN_IDENTITY="..." ./build.sh
#
# When no identity shows up, run tools/setup-signing.sh: macOS cannot build
# the certificate chain without Apple's intermediate certificate.
args=("$@")
requested=""
requested_arch=""
index=1
while (( index <= ${#args} )); do
  arg="${args[$index]}"
  case "$arg" in
    --sign)
      (( index++ ))
      requested="${args[$index]:-}"
      [[ -n "$requested" ]] || { echo "build failed: --sign needs an identity"; exit 1; }
      ;;
    --sign=*) requested="${arg#--sign=}" ;;
    --arch)
      (( index++ ))
      requested_arch="${args[$index]:-}"
      [[ -n "$requested_arch" ]] || { echo "build failed: --arch needs arm64, x86_64 or universal"; exit 1; }
      ;;
    --arch=*)
      requested_arch="${arg#--arch=}"
      [[ -n "$requested_arch" ]] || { echo "build failed: --arch needs arm64, x86_64 or universal"; exit 1; }
      ;;
  esac
  (( index++ ))
done
identity="$requested"
[[ -n "$identity" ]] || identity="${CKONNEKT_SIGN_IDENTITY:-${SIGN_IDENTITY:-}}"
# The order the identities are looked for in. A Developer ID certificate
# comes first, because it is the one that is trusted on other Macs. The
# self-signed CKonnekt certificate comes next, so a Mac without a Developer
# ID still gets a build whose alerts reach Notification Center. Apple
# Development is the fallback: it works here too, and it is the certificate
# most Macs have already.
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)
fi
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"CKonnekt"' | tr -d '"' || true)
fi
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
# An identity that was asked for by name has to be one macOS can use. Say so
# here, instead of shipping an app that did not get signed.
if [[ -n "$requested" && -n "$identity" ]]; then
  if ! security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$identity"; then
    echo "build failed: macOS has no code signing identity for '$requested'"
    echo "see what this Mac has with: security find-identity -v -p codesigning"
    echo "and run tools/setup-signing.sh when it comes up empty"
    exit 1
  fi
fi
[[ -n "$identity" ]] || identity=-
# A hash says nothing about what kind of certificate it is, so look up the
# name that goes with it. The app reports the kind in its settings.
identity_name="$identity"
if [[ "$identity" =~ '^[0-9A-Fa-f]{40}$' ]]; then
  found=$(security find-identity -v -p codesigning 2>/dev/null | grep -i -m1 "$identity" || true)
  [[ -n "$found" ]] && identity_name=$(print -r -- "$found" | sed 's/.*"\(.*\)".*/\1/')
fi

# By default the app is built for this Mac. A named architecture is built
# with the SDK's triple, so either Mac can cross-build the other; universal
# builds both and merges them with lipo.
host_arch=$(uname -m)
arch="${requested_arch:-$host_arch}"
case "$arch" in
  arm64|x86_64) build_archs=("$arch") ;;
  universal)
    if [[ "$host_arch" == "arm64" ]]; then
      build_archs=(arm64 x86_64)
    else
      build_archs=(x86_64 arm64)
    fi
    ;;
  *) echo "build failed: unknown architecture '$arch' (use arm64, x86_64 or universal)"; exit 1 ;;
esac
minimum_os=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$here/Info.plist.in")
[[ -n "$minimum_os" ]] || { echo "build failed: missing LSMinimumSystemVersion"; exit 1; }
built_bins=()
for build_arch in "${build_archs[@]}"; do
  build_log=$(mktemp)
  build_ok=1
  # The native build gets no triple; SwiftPM then builds for the host. The
  # scratch's release symlink points at whichever triple was built most
  # recently, so the binary is taken from the bin path SwiftPM reports for
  # the build that just ran, never from the symlink.
  triple_args=()
  if [[ "$build_arch" != "$host_arch" ]]; then
    triple_args=(--triple "$build_arch-apple-macosx$minimum_os")
  fi
  swift build -c "$config" --package-path "$here" --scratch-path "$scratch" \
    "${triple_args[@]}" > "$build_log" 2>&1 || build_ok=0
  arch_bin=""
  if [[ "$build_ok" == 1 ]]; then
    bin_path=$(swift build --show-bin-path -c "$config" --package-path "$here" \
      --scratch-path "$scratch" "${triple_args[@]}" | tail -1)
    arch_bin="$bin_path/$name"
  fi
  if (( ${#build_archs} > 1 )); then
    grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" | sed "s/^/$build_arch: /" || true
  else
    grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
  fi
  rm -f "$build_log"
  [[ "$build_ok" == 1 ]] || { echo "build failed ($build_arch)"; exit 1; }
  [[ -x "$arch_bin" ]] || { echo "build failed: no $build_arch binary"; exit 1; }
  built_bins+=("$arch_bin")
done
if (( ${#built_bins} > 1 )); then
  mkdir -p "$scratch/universal/$config"
  bin="$scratch/universal/$config/$name"
  lipo -create "${built_bins[@]}" -output "$bin"
else
  bin="${built_bins[1]}"
fi
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
# The build database is written when the build finishes, so it is the stamp of
# the build. The binary's own stamp is not: a build that produces the very same
# bytes does not write the binary again, and a comment that changes nothing
# would then look like a file the build did not take.
stamp="$scratch/build.db"
[[ -f "$stamp" ]] || stamp="$bin"
stale=$(find "$here/Sources" -name '*.swift' -newer "$stamp" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: $stale is newer than the build"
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
  Icon/Seasonal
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
case "$identity_name" in
  "Developer ID Application:"*) signing=developer-id ;;
  "Apple Development:"*) signing=apple-development ;;
  # The self-signed certificate made by tools/make-self-signed-cert.sh. It
  # is a real code signing identity, so macOS delivers the phone's alerts
  # to Notification Center, but it is trusted on this Mac only.
  "CKonnekt") signing=self-signed ;;
  -) ;;
  *) signing=signed ;;
esac
sed -e "s/__BUNDLE_VERSION__/$bundle_version/" \
    -e "s/__SHORT_VERSION__/$bundle_version/" \
    -e "s/__BUILD_NUMBER__/$build_number/" \
    -e "s/__COMMIT__/$commit/" \
    -e "s|__BRANCH__|$branch|" \
    -e "s/__DIRTY__/$dirty/" \
    -e "s/__CONFIGURATION__/$config/" \
    -e "s/__BUILD_DATE__/$build_date/" \
    -e "s/__SIGNING__/$signing/" \
    "$here/Info.plist.in" > "$app/Contents/Info.plist"
cp -X "$car" "$here/Resources/AppIcon.icns" "$menu_icon" "$app/Contents/Resources/"
# The seasonal vector art: the menu bar marks, the runtime app-icon overlays
# and the ornaments the windows draw.
cp "$here"/Icon/Seasonal/*.svg "$app/Contents/Resources/"
# The licences travel with the app. A GPL program has to give the licence
# to the people who get the binary, and the third-party terms have to come
# along too.
mkdir -p "$app/Contents/Resources/Licenses"
cp "$here/LICENSE" "$here/NOTICE" "$app/Contents/Resources/Licenses/"
cp "$here/THIRD_PARTY_NOTICES.md" "$app/Contents/Resources/Licenses/THIRD_PARTY_NOTICES.md"
cp "$here/Resources/Licenses/"*.txt "$app/Contents/Resources/Licenses/"
xattr -cr "$app"
sign_log=$(mktemp)
if [[ "$identity" == "-" ]]; then
  # An ad-hoc signature has no identity of its own. Give it a stable
  # designated requirement so macOS can keep permission decisions when the
  # app is rebuilt.
  if ! codesign --force --sign - \
      --requirements "=designated => identifier \"$bundle_id\"" \
      "$app" >"$sign_log" 2>&1; then
    cat "$sign_log"; rm -f "$sign_log"
    echo "build failed: the ad-hoc signature did not take"
    exit 1
  fi
else
  if ! codesign --force --sign "$identity" "$app" >"$sign_log" 2>&1; then
    cat "$sign_log"; rm -f "$sign_log"
    echo "build failed: the signature with '$identity_name' did not take"
    echo "run tools/setup-signing.sh to check this Mac's certificate chain"
    exit 1
  fi
fi
grep -v "replacing existing signature" "$sign_log" || true
rm -f "$sign_log"
if ! codesign --verify --deep --strict "$app" 2>/dev/null; then
  echo "build failed: the signature does not verify"
  exit 1
fi
team=$(codesign -dv --verbose=4 "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
app_archs=$(lipo -archs "$app/Contents/MacOS/$name")
echo "installed $app ($app_archs, signed: ${identity_name}${team:+, team: $team})"
if [[ "$identity" == "-" ]]; then
  echo "warning: no Developer ID, CKonnekt or Apple Development certificate was found; the app is signed ad hoc and Notification Center is blocked for it"
  echo "         run tools/setup-signing.sh to make this Mac ready to sign"
  echo "         or tools/make-self-signed-cert.sh to make a certificate of your own"
fi
if [[ "$signing" == "self-signed" ]]; then
  echo "note: the self-signed certificate is trusted on this Mac only. A build you"
  echo "      share with other people needs a Developer ID certificate and"
  echo "      notarisation; see the README."
fi

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
