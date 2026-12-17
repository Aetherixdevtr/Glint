#!/bin/bash
# Explicitly delivers two synthetic notifications if the distribution ID already has consent.
set -euo pipefail
[[ "$#" == 1 && "$1" == --send-tests ]] || { echo "Use --send-tests to deliver two test alerts"; exit 2; }
cd "$(dirname "$0")/../.."
work="$(mktemp -d /private/tmp/glint-notices.XXXXXXXX)"
trap 'rm -rf -- "$work"' EXIT
cp -R Package.swift Package.resolved Sources Tests "$work/"
app="$work/Glint.app"
mkdir -p "$app/Contents/MacOS"
bash Tests/MacChecks/info.sh "$app"
cd "$work"
cp Tests/MacChecks/Notifications.swift.txt Sources/Glint/main.swift
swift build --force-resolved-versions --product Glint -Xswiftc -enable-testing
cp "$(swift build --show-bin-path)/Glint" "$app/Contents/MacOS/Glint"
codesign -fs - --options runtime "$app"
"$app/Contents/MacOS/Glint"
