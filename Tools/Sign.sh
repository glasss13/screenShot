#!/bin/sh
# Keep a stable designated requirement across local rebuilds, including make clean.
set -eu
app=$1
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    /usr/bin/codesign --force --sign "$CODESIGN_IDENTITY" "$app"
else
    if command -v rcodesign >/dev/null 2>&1; then
        signer=rcodesign
    elif command -v nix >/dev/null 2>&1; then
        signer=.build/rcodesign/bin/rcodesign
        if [ ! -x "$signer" ]; then
            nix --extra-experimental-features 'nix-command flakes' build nixpkgs#rcodesign --out-link .build/rcodesign
        fi
    else
        echo 'Install rcodesign or set CODESIGN_IDENTITY to a code signing identity from Keychain.' >&2
        exit 1
    fi

    # This is a per-user development key. No trust store or Keychain changes.
    umask 077
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")
    dir="$HOME/Library/Application Support/$bundle_id/Signing"
    mkdir -p "$dir"
    identity="$dir/identity.pem"
    if [ ! -e "$identity" ]; then
        tmp=$(mktemp -d "$dir/new.XXXXXXXX")
        trap 'rm -rf "$tmp"' EXIT
        cat > "$tmp/cert.cnf" <<'CONFIG'
[req]
prompt = no
distinguished_name = subject
x509_extensions = extensions
[subject]
CN = screenShot Local Development
[extensions]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIG
        /usr/bin/openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
            -config "$tmp/cert.cnf" -keyout "$tmp/key" -out "$tmp/identity"
        /usr/bin/openssl pkcs8 -topk8 -nocrypt -in "$tmp/key" >> "$tmp/identity"
        ln "$tmp/identity" "$identity"
    fi
    "$signer" sign -C /dev/null --timestamp-url none --pem-file "$identity" "$app"
fi
/usr/bin/codesign --verify --deep --strict "$app"
