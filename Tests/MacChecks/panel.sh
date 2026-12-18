#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir "$1"
out="$(cd "$1" && pwd -P)"
work="$(mktemp -d /private/tmp/glint-panel.XXXXXXXX)"
trap 'rm -rf -- "$work"' EXIT
unset SSH_AUTH_SOCK GLINT_TEST_BUILD GLINT_TEST_VERSION
ssh-keygen -q -t ed25519 -N '' -C fixture -f "$work/release"
export GLINT_TEST_PUBLIC_KEY="$work/release.pub"
script/package_zip.sh "$work/base"
GLINT_TEST_VERSION=0.2.3 GLINT_TEST_BUILD=6 script/package_zip.sh "$work/next"
ditto -x -k "$work/base/Glint-0.2.2.zip" "$work/live"
ssh-keygen -Y sign -f "$work/release" -n glint-archive "$work/next/Glint-0.2.3.zip"
bash Tests/ReleaseChecks/verify_release_signatures.sh --pubkey "$work/release.pub" --zip "$work/next/Glint-0.2.3.zip" --sig "$work/next/Glint-0.2.3.zip.sig" --app "$work/live/Glint.app"
cp -R Package.swift Package.resolved Sources Tests "$work/"
cd "$work"
cp Tests/MacChecks/Panel.swift.txt Sources/Glint/main.swift
cat Tests/MacChecks/PanelReadings.swift.txt >> Sources/Glint/Services.swift
swift build --force-resolved-versions --product Glint -Xswiftc -enable-testing
app="$work/Probe.app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --show-bin-path)/Glint" "$app/Contents/MacOS/Glint"
cp "$work/live/Glint.app/Contents/Info.plist" "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "local.glint.panel.$(uuidgen)" "$app/Contents/Info.plist"
codesign -fs - --options runtime "$app"
"$app/Contents/MacOS/Glint" "$work" "$out"
