#!/bin/bash
# Creates a self-signed code-signing certificate in the login keychain. build-app.sh
# picks it up, so macOS keeps VoiceInput's privacy permissions across rebuilds.
# The certificate is not added to the trusted ones: it only gives the app a stable identity.
set -euo pipefail
NAME="whispr local signing"
KEYCHAIN="$(security login-keychain | sed -E 's/^ *"(.*)"$/\1/')"

if security find-certificate -c "$NAME" "$KEYCHAIN" > /dev/null 2>&1; then
  echo "Certificate \"$NAME\" already exists"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF

PASS="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 3650 \
  -config "$TMP/cert.conf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2> /dev/null
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/cert.p12" -passout "pass:$PASS"
# Not exportable (-x); only codesign may use the key.
security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$PASS" -x -T /usr/bin/codesign
echo "Created \"$NAME\""
