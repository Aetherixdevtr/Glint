#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")/../.." && pwd -P)"
builder="$project_dir/script/build_and_run.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/glint-stage-test.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

reject() {
  if "$@"; then
    echo "Expected failure: $*" >&2
    exit 1
  fi
}

mkdir "$work/source" "$work/homebrew" "$work/nonempty"
touch "$work/nonempty/.keep"
reject "$builder" --stage
reject "$builder" --stage "$work/missing"
reject "$builder" --stage "$work/nonempty"
reject env GLINT_STAGE_CHANNEL=invalid "$builder" --stage "$work/source"
reject "$project_dir/install.sh" --unknown
[[ -f "$work/nonempty/.keep" && ! -e "$work/nonempty/Glint.app" ]]

env -u GLINT_STAGE_CHANNEL "$builder" --stage "$work/source"
GLINT_STAGE_CHANNEL=homebrew "$builder" --stage "$work/homebrew"
for channel in source homebrew; do
  bundle="$work/$channel/Glint.app"
  info="$bundle/Contents/Info.plist"
  [[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.cetinhasan.Glint.macOS ]]
  [[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == 0.2.0 ]]
  [[ "$(plutil -extract CFBundleVersion raw "$info")" == 3 ]]
  [[ "$(plutil -extract GlintInstallChannel raw "$info")" == "$channel" ]]
  [[ "$(lipo -archs "$bundle/Contents/MacOS/Glint")" == "$(uname -m)" ]]
  codesign --verify --strict "$bundle"
  signature="$(codesign --display --verbose=4 "$bundle" 2>&1)"
  grep -q '^Signature=adhoc$' <<< "$signature"
done
