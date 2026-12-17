#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$(mktemp -d "${TMPDIR:-/tmp}/glint-binary.XXXXXXXX")"
trap 'rm -rf -- "$root"' EXIT
unset SSH_AUTH_SOCK GLINT_TEST_BUILD GLINT_TEST_VERSION
for key in release other; do
  ssh-keygen -q -t ed25519 -N '' -C fixture -f "$root/$key"
done
export GLINT_TEST_PUBLIC_KEY="$root/release.pub"
script/package_zip.sh "$root/base"
GLINT_TEST_VERSION=0.2.1 GLINT_TEST_BUILD=4 script/package_zip.sh "$root/next"
ditto -x -k "$root/base/Glint-0.2.0.zip" "$root/live"
cp "$root/next/Glint-0.2.1.zip" "$root/good.zip"
cp "$root/good.zip" "$root/wrong.zip"
head -c 500 "$root/good.zip" > "$root/truncated.zip"
ssh-keygen -Y sign -f "$root/release" -n glint-archive "$root/good.zip"
ssh-keygen -Y sign -f "$root/other" -n glint-archive "$root/wrong.zip"
cp "$root/good.zip.sig" "$root/truncated.zip.sig"
cat > "$root/main.swift" <<'SWIFT'
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let app = root.appendingPathComponent("live/Glint.app")
let signer = ReleaseSigner.installed(in: app)!
let base = ReleaseVersion("0.2.0")!
let next = ReleaseVersion("0.2.1")!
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
try reject("wrong", next, keeping: base)
try reject("truncated", next, keeping: base)
try reject("good", ReleaseVersion("0.2.2")!, keeping: base)
try apply("good", next)
try reject("good", next, keeping: next)
print("Binary upgrade 0.2.0 -> 0.2.1 OK. Wrong key, truncation, wrong version and replay rejected.")
SWIFT
swiftc -swift-version 6 Sources/GlintUpdates/*.swift "$root/main.swift" -o "$root/check"
"$root/check" "$root"
