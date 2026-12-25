#!/bin/bash
# Builds and signs VoiceInput.app, only when the sources are newer than the bundle.
# Signs with VIBE_SIGN_ID, else the certificate from create-signing-cert.sh, else ad-hoc:
# with ad-hoc signing every new build loses its privacy permissions.
set -euo pipefail
cd "$(dirname "$0")/VoiceInput"
APP=.build/VoiceInput.app
STAGE=.build/stage/VoiceInput.app

SIGN_ID="${VIBE_SIGN_ID:-}"
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID="whispr local signing"
  security find-certificate -c "$SIGN_ID" > /dev/null 2>&1 || SIGN_ID="-"
fi

if [[ -d "$APP" && -z "$(find Package.swift VoiceInput -newer "$APP/Contents/_CodeSignature/CodeResources" -print -quit)" ]]; then
  exit 0
fi

echo "→ Building VoiceInput.app…"
swift build -c release
rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/VoiceInput" "$STAGE/Contents/MacOS/"
cp VoiceInput/Info.plist "$STAGE/Contents/"
codesign --force --sign "$SIGN_ID" "$STAGE"
# Replace the old bundle only after signing succeeded.
rm -rf "$APP"
mv "$STAGE" "$APP"
