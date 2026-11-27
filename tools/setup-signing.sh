#!/bin/zsh
# Makes this Mac ready to sign CKonnekt.
#
# Signing needs two things, and people usually only have one of them:
#
#   1. A certificate with its private key in the login keychain.
#      Xcode makes one: Settings -> Accounts -> Manage Certificates -> the
#      + button -> Apple Development. That one is free and is enough for
#      this Mac. Developer ID Application needs a paid Apple Developer
#      Program membership, and it is the one to use for a build you share.
#
#   2. The Apple intermediate certificate that issued it. macOS only builds
#      a signing chain when that intermediate is installed, and a Mac that
#      has not signed anything for a while often carries only the retired
#      ones. Without it the error is "unable to build chain to self-signed
#      root", and no identity shows up at all.
#
# This script installs the intermediates that are missing and reports what
# is left to do. It needs no administrator password and changes nothing
# else.
#
# Usage: tools/setup-signing.sh

set -euo pipefail

ca="https://www.apple.com/certificateauthority"
login_kc="$HOME/Library/Keychains/login.keychain-db"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

keychains() {
  security list-keychains | tr -d '"'
}

# The intermediate that an issuer name calls for.
intermediate_for() {
  case "$1" in
    *"OU=G3"*) print -r -- "AppleWWDRCAG3.cer" ;;
    *"OU=G4"*) print -r -- "AppleWWDRCAG4.cer" ;;
    *"OU=G5"*) print -r -- "AppleWWDRCAG5.cer" ;;
    *"OU=G6"*) print -r -- "AppleWWDRCAG6.cer" ;;
    *"Developer ID Certification Authority G2"*) print -r -- "DeveloperIDG2CA.cer" ;;
    *"Developer ID Certification Authority"*) print -r -- "DeveloperIDCA.cer" ;;
  esac
}

# How many identities macOS will actually use for signing.
identity_count() {
  security find-identity -v -p codesigning 2>/dev/null | grep -c '^[0-9 ]*)' || true
}

print -r -- "Looking for a code signing identity..."
count=$(identity_count)
if (( count > 0 )); then
  security find-identity -v -p codesigning
  print -r -- ""
  print -r -- "This Mac is ready to sign."
  exit 0
fi

print -r -- "No usable identity yet. Checking the certificate chain."

# Every certificate in the keychain search list, one per file.
: > "$tmp/all.pem"
while IFS= read -r kc; do
  security find-certificate -a -p "$kc" 2>/dev/null >> "$tmp/all.pem" || true
done < <(keychains)

awk -v out="$tmp" '
  /-----BEGIN CERTIFICATE-----/ { n++; file = sprintf("%s/cert%03d.pem", out, n) }
  n > 0 { print > file }
' "$tmp/all.pem"

# The intermediates our own signing certificates need.
needed=()
for cert in "$tmp"/cert*.pem(N); do
  subject=$(openssl x509 -in "$cert" -noout -subject -nameopt RFC2253 2>/dev/null || true)
  case "$subject" in
    *"Apple Development"*|*"Developer ID Application"*|*"Mac Developer Application"*) ;;
    *) continue ;;
  esac
  issuer=$(openssl x509 -in "$cert" -noout -issuer -nameopt RFC2253 2>/dev/null || true)
  file=$(intermediate_for "$issuer")
  [[ -n "$file" ]] || continue
  [[ " ${needed[*]} " == *" $file "* ]] || needed+=("$file")
done

if (( ${#needed} == 0 )); then
  print -r -- ""
  print -r -- "There is no signing certificate on this Mac yet. Make one in Xcode:"
  print -r -- ""
  print -r -- "  1. Xcode -> Settings... -> Accounts."
  print -r -- "  2. Add your Apple ID, then pick the account."
  print -r -- "  3. Manage Certificates -> the + button -> Apple Development."
  print -r -- ""
  print -r -- "Developer ID Application appears in that list only when the account"
  print -r -- "is in the paid Apple Developer Program. Run this script again after"
  print -r -- "Xcode has made the certificate."
  exit 1
fi

for file in "${needed[@]}"; do
  if ! curl -fsSL -o "$tmp/$file" "$ca/$file"; then
    print -r -- "warning: could not download $file"
    continue
  fi
  sha1=$(openssl x509 -inform der -in "$tmp/$file" -noout -fingerprint -sha1 \
    | sed 's/.*=//; s/://g' | tr '[:upper:]' '[:lower:]')
  have=no
  while IFS= read -r kc; do
    if security find-certificate -a -Z "$kc" 2>/dev/null \
        | grep -qi "SHA-1 hash: $sha1"; then
      have=yes
      break
    fi
  done < <(keychains)
  if [[ "$have" == yes ]]; then
    print -r -- "ok: $file is already installed"
  else
    security add-certificates -k "$login_kc" "$tmp/$file"
    print -r -- "installed $file into the login keychain"
  fi
done

print -r -- ""
count=$(identity_count)
if (( count > 0 )); then
  security find-identity -v -p codesigning
  print -r -- ""
  print -r -- "This Mac is ready to sign. Run ./build.sh."
  exit 0
fi

print -r -- "The certificate is there, but macOS still will not use it. That means"
print -r -- "the private key is missing from the login keychain. Delete the"
print -r -- "certificate in Xcode (Manage Certificates) and make a new one; Xcode"
print -r -- "writes the key and the certificate together."
exit 1
