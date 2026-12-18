#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")/../.." && pwd -P)"
builder="$project_dir/script/build_and_run.sh"
packager="$project_dir/script/package_zip.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/glint-stage-test.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

reject() {
  if "$@"; then
    echo "Expected failure: $*" >&2
    exit 1
  fi
}

mkdir "$work/source" "$work/nonempty"
touch "$work/nonempty/.keep"
reject "$builder" --stage
reject "$builder" --stage "$work/missing"
reject "$builder" --stage "$work/nonempty"
reject env GLINT_STAGE_CHANNEL=homebrew "$builder" --stage "$work/source"
reject "$builder" --zip-stage "$work/nonempty"
reject "$packager" "$work/nonempty"
reject env -u GLINT_TEST_PUBLIC_KEY GLINT_TEST_VERSION=0.2.3 GLINT_TEST_BUILD=6 "$builder" --zip-stage "$work/source"
reject env GLINT_TEST_PUBLIC_KEY="$work/missing-key.pub" "$builder" --zip-stage "$work/source"
reject "$project_dir/install.sh" --unknown
[[ -f "$work/nonempty/.keep" && ! -e "$work/nonempty/Glint.app" ]]

env -u GLINT_STAGE_CHANNEL "$builder" --stage "$work/source"

verify_bundle() {
  local bundle="$1" version="$2" build_number="$3" channel="$4"
  local info signature
  info="$bundle/Contents/Info.plist"
  [[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.cetinhasan.Glint.macOS ]]
  [[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == "$version" ]]
  [[ "$(plutil -extract CFBundleVersion raw "$info")" == "$build_number" ]]
  [[ "$(plutil -extract GlintInstallChannel raw "$info")" == "$channel" ]]
  codesign --verify --strict "$bundle"
  signature="$(codesign --display --verbose=4 "$bundle" 2>&1)"
  grep -q '^Signature=adhoc$' <<< "$signature"
}

verify_bundle "$work/source/Glint.app" 0.2.2 5 source
[[ "$(lipo -archs "$work/source/Glint.app/Contents/MacOS/Glint")" == "$(uname -m)" ]]

ssh-keygen -q -t ed25519 -N '' -C 'Glint packaging test' -f "$work/release-key"
public_key="$work/release-key.pub"
env -u GLINT_TEST_VERSION -u GLINT_TEST_BUILD GLINT_TEST_PUBLIC_KEY="$public_key" "$packager" "$work/base"
GLINT_TEST_PUBLIC_KEY="$public_key" GLINT_TEST_VERSION=0.2.3 GLINT_TEST_BUILD=6 "$packager" "$work/upgrade"

verify_zip() {
  local output="$1" version="$2" build_number="$3"
  local archive="Glint-$version.zip" bundle checksum architectures
  (cd "$output" && shasum -a 256 -c "$archive.sha256")
  read -r checksum _ < "$output/$archive.sha256"
  grep -Fxq "  version \"$version\"" "$output/glint.rb"
  grep -Fxq "  sha256 \"$checksum\"" "$output/glint.rb"
  grep -Fxq '  app "Glint.app"' "$output/glint.rb"
  /usr/bin/ditto -x -k "$output/$archive" "$output/extracted"
  bundle="$output/extracted/Glint.app"
  verify_bundle "$bundle" "$version" "$build_number" binary
  architectures="$(lipo -archs "$bundle/Contents/MacOS/Glint")"
  [[ "$architectures" == 'arm64 x86_64' || "$architectures" == 'x86_64 arm64' ]]
  [[ "$(cat "$bundle/Contents/Resources/ReleaseKey.pub")" == "$(awk '{print $1, $2}' "$public_key")" ]]
}

verify_zip "$work/base" 0.2.2 5
verify_zip "$work/upgrade" 0.2.3 6
