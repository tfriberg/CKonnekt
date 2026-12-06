#!/bin/zsh
# Makes a self-signed code signing certificate for CKonnekt.
#
# A build that is signed ad hoc cannot deliver the phone's alerts to
# Notification Center: macOS refuses it with UNErrorDomain code 1. A
# certificate fixes that. This script makes one that nobody else has to
# trust, so a Mac can sign CKonnekt without a paid Apple Developer Program
# membership.
#
# What it makes:
#
#   - A 2048 bit RSA key and a self-signed certificate, valid for ten
#     years, with the Code Signing key usage and no CA capability.
#   - The identity in the login keychain, so codesign can use it and the
#     private key never leaves the keychain.
#   - The certificate trusted for code signing, so macOS accepts the
#     signature. Trusting it is what makes the identity show up in
#     `security find-identity -v -p codesigning`.
#
# The certificate is not published and not committed. Anyone who wants to
# sign CKonnekt for themselves runs this script on their own Mac; a
# certificate that is trusted on one Mac says nothing about another.
#
# Usage: tools/make-self-signed-cert.sh [--name "CKonnekt"] [--years 10]
#        tools/make-self-signed-cert.sh --check      report what is there
#        tools/make-self-signed-cert.sh --remove     take the identity away
#
# A build that other people install still wants a Developer ID certificate
# and notarisation. See the README.

set -euo pipefail

name="CKonnekt"
years=10
action="make"

while (( $# )); do
    case "$1" in
        --name)
            name="${2:?--name needs a name}"
            shift 2
            ;;
        --years)
            years="${2:?--years needs a number}"
            shift 2
            ;;
        --check)
            action="check"
            shift
            ;;
        --remove)
            action="remove"
            shift
            ;;
        -h|--help)
            sed -n '2,30p' "$0"
            exit 0
            ;;
        *)
            print -r -- "make-self-signed-cert failed: unknown argument $1"
            exit 1
            ;;
    esac
done

keychain="$HOME/Library/Keychains/login.keychain-db"
[[ -f "$keychain" ]] || keychain="$HOME/Library/Keychains/login.keychain"

# The identity as macOS sees it.
find_identity() {
    security find-identity -v -p codesigning 2>/dev/null \
        | grep -F "\"$name\"" | head -1 || true
}

case "$action" in
    check)
        print -r -- "Looking for a code signing identity named \"$name\"..."
        found=$(find_identity)
        if [[ -n "$found" ]]; then
            print -r -- "$found"
            print -r -- ""
            print -r -- "This Mac can sign with it: ./build.sh --sign \"$name\""
        else
            print -r -- "There is none."
            print -r -- "Make one with: tools/make-self-signed-cert.sh"
        fi
        exit 0
        ;;
    remove)
        print -r -- "Taking the identity \"$name\" out of the keychain..."
        security delete-identity -c "$name" "$keychain" >/dev/null 2>&1 || true
        print -r -- "done"
        exit 0
        ;;
esac

existing=$(find_identity)
if [[ -n "$existing" ]]; then
    print -r -- "This Mac already has a code signing identity named \"$name\":"
    print -r -- "$existing"
    print -r -- ""
    print -r -- "Nothing was changed. Sign with it: ./build.sh --sign \"$name\""
    exit 0
fi

print -r -- "Making a self-signed code signing certificate named \"$name\"..."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The configuration is written with the name already put in, because a
# certificate's subject has to carry a real value and openssl reads an
# unexpanded $name as an empty one.
cat > "$work/openssl.cnf" <<CONFIG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no

[dn]
CN = $name
O = CKonnekt

[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CONFIG

# LibreSSL is the one that is always on a Mac, and its PKCS#12 output is
# what the keychain reads. A newer openssl writes a file the keychain
# refuses, which is why the script does not ask for whichever is first.
openssl_bin=/usr/bin/openssl
[[ -x "$openssl_bin" ]] || openssl_bin=$(command -v openssl) || {
    print -r -- "make-self-signed-cert failed: no openssl on this Mac"
    exit 1
}

"$openssl_bin" req -x509 -newkey rsa:2048 -nodes \
    -keyout "$work/key.pem" -out "$work/cert.pem" \
    -days "$(( years * 365 ))" -config "$work/openssl.cnf" >/dev/null 2>&1 || {
    print -r -- "make-self-signed-cert failed: openssl could not make the certificate"
    exit 1
}

# The password is only here for the moment the file is written and read.
# It protects nothing that matters: the file is deleted straight after.
password=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')
"$openssl_bin" pkcs12 -export \
    -out "$work/identity.p12" -inkey "$work/key.pem" -in "$work/cert.pem" \
    -passout "pass:$password" >/dev/null 2>&1 || {
    print -r -- "make-self-signed-cert failed: the identity file could not be written"
    exit 1
}

print -r -- "Putting the identity in the login keychain..."
security import "$work/identity.p12" -k "$keychain" -P "$password" \
    -T /usr/bin/codesign >/dev/null 2>&1 || {
    print -r -- "make-self-signed-cert failed: the keychain would not take the identity"
    exit 1
}

# The trust is what makes the identity usable. Without it macOS lists the
# certificate as not trusted and refuses to sign with it as a code signing
# identity. This takes a minute: macOS checks the certificate against the
# system policy, and the wait is macOS's, not the script's.
print -r -- "Trusting the certificate for code signing (this takes a minute)..."
security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" \
    "$work/cert.pem" >/dev/null 2>&1 || {
    print -r -- "make-self-signed-cert failed: the certificate could not be trusted"
    print -r -- "run this again with the login keychain unlocked"
    exit 1
}

found=$(find_identity)
if [[ -z "$found" ]]; then
    print -r -- "make-self-signed-cert failed: the identity is not there after it was made"
    exit 1
fi

print -r -- ""
print -r -- "$found"
print -r -- ""
print -r -- "This Mac can now sign CKonnekt with it:"
print -r -- ""
print -r -- "  ./build.sh --sign \"$name\""
print -r -- ""
print -r -- "The build.sh picks it up on its own when no Developer ID certificate"
print -r -- "is present. The private key stays in the login keychain, and the"
print -r -- "certificate is not published: anyone who wants to sign CKonnekt"
print -r -- "runs this script on their own Mac."
