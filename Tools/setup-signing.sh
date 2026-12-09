#!/bin/bash
# One-time setup: a local code-signing certificate for DockDock builds.
#
# Ad-hoc signed apps get a new identity from macOS on every build, so permissions such as Accessibility
# are lost after each update. Signing every build with the same certificate keeps them.
#
# The certificate lives in its own keychain in ~/.dockdock-signing (not the login keychain), unlocked with a
# random password stored next to it, so builds never ask for your login password. Nothing here goes into
# the repository. build.sh uses the certificate when it exists and falls back to ad-hoc signing otherwise.
set -euo pipefail

DIR="$HOME/.dockdock-signing"
KC="$DIR/signing.keychain-db"
PWFILE="$DIR/keychain-password"
NAME="DockDock Local Signing"

if [ -f "$KC" ]; then
    echo "Already set up: $KC"
    exit 0
fi

mkdir -p "$DIR"
chmod 700 "$DIR"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PW="$(openssl rand -hex 24)"
P12PW="$(openssl rand -hex 16)"
umask 077
printf '%s' "$PW" > "$PWFILE"

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
    -config "$WORK/cert.cnf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -out "$WORK/id.p12" -passout "pass:$P12PW"

security create-keychain -p "$PW" "$KC"
security set-keychain-settings "$KC"          # no auto-lock
security unlock-keychain -p "$PW" "$KC"
security import "$WORK/id.p12" -k "$KC" -P "$P12PW" -f pkcs12 -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PW" "$KC" >/dev/null

echo "Created \"$NAME\" in $KC"
security find-certificate -c "$NAME" -Z "$KC" | grep SHA-1
