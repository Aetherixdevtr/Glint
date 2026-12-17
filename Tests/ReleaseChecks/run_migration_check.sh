#!/usr/bin/env bash
# Compiles real v0.1 (5543d415) GlintCore sources as writer and current v0.2 GlintCore sources as verifier,
# running both against the same isolated /private/tmp home and temporary UserDefaults suite.
# Never touches live user preferences, live hooks, or personal data.
set -euo pipefail
export LC_ALL=C

project_dir="$(cd -- "$(dirname -- "$0")/../.." && pwd -P)"
v01_commit="5543d41568c2376ad48e7caecdfed9e5a9bf60e5"

work="$(mktemp -d /private/tmp/glint-migration-runner.XXXXXXXX)"
chmod 700 "$work"
home="$work/home"
mkdir -m 700 "$home"
domain="com.cetinhasan.Glint.migration.$(uuidgen)"

cleanup() {
  defaults delete "$domain" >/dev/null 2>&1 || true
  rm -rf -- "$work"
}
trap cleanup EXIT

mkdir -p "$work/v01"
git -C "$project_dir" archive "$v01_commit" Sources/GlintCore | tar -x -C "$work/v01"
[[ -f "$work/v01/Sources/GlintCore/ProviderConnection.swift" ]] || {
  echo "Missing Sources/GlintCore/ProviderConnection.swift in commit $v01_commit" >&2
  exit 1
}

common=(Dashboard Limits NotchEffect GrokDesktopCache ServicePrivacy ActivityBridge ProviderConnection)
old=()
new=()
for name in "${common[@]}"; do
  old+=("$work/v01/Sources/GlintCore/$name.swift")
  new+=("$project_dir/Sources/GlintCore/$name.swift")
done
fixture="$project_dir/Tests/ReleaseChecks/MigrationFixture.swift"
swiftc -swift-version 6 -DV01_WRITER "${old[@]}" "$fixture" -o "$work/v01-writer"
swiftc -swift-version 6 "${new[@]}" "$project_dir/Sources/GlintCore/LowQuotaHistory.swift" \
  "$project_dir/Sources/GlintCore/QuotaCountdown.swift" "$fixture" -o "$work/v02-verifier"

old_exec="/Applications/Glint.app/Contents/MacOS/Glint"
new_exec="$home/Applications/Glint.app/Contents/MacOS/Glint"

"$work/v01-writer" "$home" "$domain" "$old_exec"
"$work/v02-verifier" "$home" "$domain" "$old_exec" "$new_exec"
