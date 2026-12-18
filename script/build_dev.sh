#!/bin/bash
# This copy has separate preferences and IPC endpoints. Never touch the installed app.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.dev-stage.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
out="$PWD/dist/Glint Dev.app"
if [[ -e "$out" || -L "$out" ]]; then
  [[ ! -L "$out" && "$(plutil -extract CFBundleIdentifier raw "$out/Contents/Info.plist")" == com.cetinhasan.Glint.dev ]] || exit 1
  if ps -axo comm= | grep -Fx "$out/Contents/MacOS/Glint"; then
    echo 'Quit Glint Dev before rebuilding.' >&2
    exit 1
  fi
fi
bash script/build_and_run.sh --stage "$stage"
app="$stage/Glint.app"
info="$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string com.cetinhasan.Glint.dev "$info"
plutil -replace CFBundleName -string "Glint Dev" "$info"
plutil -remove GlintInstallChannel "$info"
rm -f "$app/Contents/Resources/ReleaseKey.pub"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict "$app"
if [[ -d "$out" ]]; then mv "$out" "$stage/previous"; fi
mv "$app" "$out"
echo "$out"
