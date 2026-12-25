#!/bin/bash
# Builds and signs VoiceInput.app, only when the sources are newer than the bundle:
# with ad-hoc signing every new build loses its privacy permissions.
# Set VIBE_SIGN_ID to a code-signing certificate name to keep them across builds.
set -euo pipefail
cd "$(dirname "$0")/VoiceInput"
APP=.build/VoiceInput.app

if [[ -d "$APP" && -z "$(find Package.swift VoiceInput -newer "$APP/Contents/_CodeSignature/CodeResources" -print -quit)" ]]; then
  exit 0
fi

echo "→ Building VoiceInput.app…"
swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/VoiceInput" "$APP/Contents/MacOS/"
cp VoiceInput/Info.plist "$APP/Contents/"
codesign --force --sign "${VIBE_SIGN_ID:--}" "$APP"
