#!/usr/bin/env bash
# Read-only preflight for a direct-download build. Never signs or submits an artifact.
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="${1:-dist/Glint.app}"
plutil -lint "$bundle/Contents/Info.plist"
codesign --verify --strict --verbose=2 "$bundle"
details=$(codesign -dvv "$bundle" 2>&1)
if ! grep -Eq '[(,]runtime[),]' <<< "$details"; then
    echo 'Missing Hardened Runtime.' >&2
    exit 1
fi
if ! grep -q '^Authority=Developer ID Application:' <<< "$details"; then
    echo 'Missing Developer ID Application signature. Keep this build local.' >&2
    exit 1
fi
xcrun stapler validate "$bundle"
spctl --assess --type execute -vv "$bundle"
