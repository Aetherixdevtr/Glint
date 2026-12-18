#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$(mktemp -d "${TMPDIR:-/tmp}/glint-binary.XXXXXXXX")"
cleanup() {
  if [[ -n "${mounted:-}" ]]; then hdiutil detach "$root/volume" || return 1; fi
  rm -rf -- "$root"
}
trap cleanup EXIT
mounted=""
unset SSH_AUTH_SOCK GLINT_TEST_BUILD GLINT_TEST_VERSION
for key in release other; do
  ssh-keygen -q -t ed25519 -N '' -C fixture -f "$root/$key"
done
export GLINT_TEST_PUBLIC_KEY="$root/release.pub"
script/package_zip.sh "$root/base"
GLINT_TEST_VERSION=0.2.3 GLINT_TEST_BUILD=6 script/package_zip.sh "$root/next"
ditto -x -k "$root/base/Glint-0.2.2.zip" "$root/live"
cp "$root/next/Glint-0.2.3.zip" "$root/good.zip"
cp "$root/good.zip" "$root/wrong.zip"
head -c 500 "$root/good.zip" > "$root/truncated.zip"
ssh-keygen -Y sign -f "$root/release" -n glint-archive "$root/good.zip"
ssh-keygen -Y sign -f "$root/other" -n glint-archive "$root/wrong.zip"
cp "$root/good.zip.sig" "$root/truncated.zip.sig"
# Optional bounded scratch volume. Never fill the host filesystem or the user's installation.
if [[ "${1:-}" == --low-space || "${1:-}" == --hfs ]]; then
  filesystem=APFS
  if [[ "$1" == --hfs ]]; then filesystem=HFS+; fi
  hdiutil create -size 128m -fs "$filesystem" -volname GlintFixture "$root/fixture.dmg"
  mkdir "$root/volume"
  hdiutil attach -nobrowse -noautoopen -mountpoint "$root/volume" "$root/fixture.dmg"
  mounted=1
  [[ "$(stat -f %d "$root/volume")" != "$(stat -f %d "$root")" ]]
  ditto "$root/live" "$root/volume/live"
fi
if [[ "${1:-}" == --low-space ]]; then
  free_kb=$(df -k "$root/volume" | awk 'END { print $4 }')
  (( free_kb > 2048 && free_kb <= 131072 ))
  # APFS metadata consumes space beyond df's estimate. Leave room for directory entries.
  /usr/bin/python3 - "$root/volume/padding" <<'PYTHON'
import errno, os, sys
with open(sys.argv[1], "xb", buffering=0) as f:
    try:
        for _ in range(2048):
            f.write(bytes(65536))
        raise RuntimeError("scratch volume larger than expected")
    except OSError as error:
        if error.errno != errno.ENOSPC or f.tell() < 2097152:
            raise
        f.truncate(f.tell() - 1048576)
        os.fsync(f.fileno())
PYTHON
fi
cat > "$root/main.swift" <<'SWIFT'
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let app = root.appendingPathComponent("live/Glint.app")
let signer = ReleaseSigner.installed(in: app)!
let base = ReleaseVersion("0.2.2")!
let next = ReleaseVersion("0.2.3")!
func apply(_ name: String, _ version: ReleaseVersion) throws {
    try Installation.applyArchive(root.appendingPathComponent(name + ".zip"), version: version,
                                  signer: signer, destination: app)
}
func reject(_ name: String, _ requested: ReleaseVersion, keeping current: ReleaseVersion) throws {
    do {
        try apply(name, requested)
        fatalError("Bad upgrade accepted")
    } catch UpdateFailure.trust, UpdateFailure.invalid {}
    try Installation.validate(app, version: current, channel: "binary")
    let contents = try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)
    precondition(contents == ["Glint.app"])
}
let volume = root.appendingPathComponent("volume")
if FileManager.default.fileExists(atPath: volume.path) {
    let limited = volume.appendingPathComponent("live/Glint.app")
    let archive = root.appendingPathComponent("good.zip")
    try Installation.validate(limited, version: base, channel: "binary")
    let lowSpace = FileManager.default.fileExists(atPath: volume.appendingPathComponent("padding").path)
    do {
        try Installation.applyArchive(archive, version: next, signer: signer, destination: limited)
        fatalError("Expected update to be declined")
    } catch let failure as UpdateFailure {
        precondition(lowSpace ? (failure == .unpack || failure == .diskFull) : failure == .manualInstall)
    }
    try Installation.validate(limited, version: base, channel: "binary")
    let files = try FileManager.default.contentsOfDirectory(atPath: limited.deletingLastPathComponent().path)
    precondition(files == ["Glint.app"])
    if lowSpace {
        try FileManager.default.removeItem(at: volume.appendingPathComponent("padding"))
        try Installation.applyArchive(archive, version: next, signer: signer, destination: limited)
        try Installation.validate(limited, version: next, channel: "binary")
        print("PASS low disk, intact base, staging cleanup, retry")
    } else {
        print("PASS HFS+ manual update, intact base, staging cleanup")
    }
}
try reject("wrong", next, keeping: base)
try reject("truncated", next, keeping: base)
try reject("good", ReleaseVersion("\(next.major).\(next.minor).\(next.patch + 1)")!, keeping: base)
try apply("good", next)
try reject("good", next, keeping: next)
print("Binary upgrade 0.2.2 -> 0.2.3 OK. Wrong key, truncation, wrong version and replay rejected.")
SWIFT
swiftc -swift-version 6 Sources/GlintUpdates/*.swift "$root/main.swift" -o "$root/check"
"$root/check" "$root"
