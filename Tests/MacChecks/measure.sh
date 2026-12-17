#!/bin/bash
# Run on a Mac with a GUI session. Only temporary copies receive the measurement harness.
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD"
work="$(mktemp -d /private/tmp/glint-measure.XXXXXXXX)"
trap 'rm -rf -- "$work"' EXIT
out="${1:?new output directory}"
mkdir "$out"
out="$(cd "$out" && pwd -P)"
case "$2" in
  old) git archive 5543d41568c2376ad48e7caecdfed9e5a9bf60e5 -- Package.swift Package.resolved Sources Tests | tar xf - -C "$work" ;;
  new) cp -R Sources Tests Package.swift Package.resolved "$work" ;;
  *) exit 2 ;;
esac
cd "$work"
delegate=Sources/Glint/AppDelegate.swift
sed -i '' -e 's/panel.orderFrontRegardless()/panel.orderOut(nil)/' -e '/NSApp.activate(ignoringOtherApps:/d' -e '/settings?.makeKeyAndOrderFront(nil)/d' -e '/func applicationDidFinishLaunching.*{/a\
        defer { runMeasurement() }
' "$delegate"
cat "$root/Tests/MacChecks/Measure.swift.txt" >> "$delegate"
swift build -c release --force-resolved-versions --product Glint -Xswiftc -I -Xswiftc "$root/Tests/MacChecks" > "$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
bin="$(swift build -c release --show-bin-path)/Glint"
pids=()
for i in 1 2 3; do
  app="$work/$i/Glint.app"
  mkdir -p "$app/Contents/MacOS"
  cp "$bin" "$app/Contents/MacOS/Glint"
  strip -S -x "$app/Contents/MacOS/Glint"
  bash "$root/Tests/MacChecks/info.sh" "$app"
  plutil -replace CFBundleIdentifier -string "local.glint.measure.$(uuidgen)" "$app/Contents/Info.plist"
  codesign -fs - --options runtime "$app"
  "$app/Contents/MacOS/Glint" "${3:-full}" > "$out/$i.csv" 2>"$out/$i.log" &
  pids+=("$!")
  if [[ "${3:-}" == --smoke ]]; then break; fi
  sleep 2
done
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=$?; done
exit "$status"
