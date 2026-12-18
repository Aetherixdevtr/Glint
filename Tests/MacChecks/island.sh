#!/bin/bash
# Release-only instrumented copy. Keep the installed Glint, user preferences and providers untouched.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
work=$(mktemp -d /private/tmp/glint-island.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cp -R Package.swift Package.resolved Sources Tests "$work/"
cd "$work"
cat Tests/MacChecks/PanelReadings.swift.txt >> Sources/Glint/Services.swift
cat Tests/MacChecks/Island.swift.txt >> Sources/Glint/AppDelegate.swift
cat > Sources/Glint/main.swift <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        try await AppDelegate().checkIsland()
        exit(0)
    } catch {
        print("FAIL", error)
        exit(1)
    }
}
app.run()
SWIFT
swift build -c release --force-resolved-versions --product Glint -Xswiftc -enable-testing \
  -Xswiftc -I -Xswiftc "$root/Tests/MacChecks" >&2
app="$work/Probe.app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Glint" "$app/Contents/MacOS/Glint"
bash Tests/MacChecks/info.sh "$app"
plutil -replace CFBundleIdentifier -string "local.glint.panel.$(uuidgen)" "$app/Contents/Info.plist"
codesign -fs - --options runtime "$app"
"$app/Contents/MacOS/Glint"
