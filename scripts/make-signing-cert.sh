#!/bin/sh
# Create a persistent signing identity without changing system trust settings.
set -eu
umask 077

name="LifemartBar Local Release"
keychain="$HOME/Library/Keychains/login.keychain-db"
identities=$(security find-identity -p codesigning "$keychain")
if printf '%s\n' "$identities" | grep -Fq "$name"; then
    echo "Found $name in the login keychain."
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF

# /usr/bin/openssl (LibreSSL) writes a PKCS#12 that `security import` accepts.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -config "$tmp/cert.conf" -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
/usr/bin/openssl rand -hex 32 > "$tmp/passphrase"
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -out "$tmp/identity.p12" -passout "file:$tmp/passphrase"

# Grant codesign access only to the new private key.
security import "$tmp/identity.p12" -k "$keychain" -P "$(cat "$tmp/passphrase")" -T /usr/bin/codesign >/dev/null
echo "Created $name in the login keychain."
