#!/usr/bin/env bash
# Offline Git origin and ephemeral SSH key. SwiftPM may download pinned dependencies.
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$(mktemp -d "${TMPDIR:-/tmp}/glint-signed.XXXXXXXX")"
trap 'rm -rf -- "$root"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset SSH_AUTH_SOCK
ssh-keygen -q -t ed25519 -N '' -C fixture -f "$root/key"
mkdir "$root/origin" "$root/stage"
cp -R Assets Formula Sources Tests script Package.swift Package.resolved LICENSE "$root/origin/"
cp "$root/key.pub" "$root/origin/Assets/ReleaseKey.pub"
(
  cd "$root/origin"
  git init -q
  git config user.name Fixture
  git config user.email glint@example.invalid
  git add .
  git commit -qm fixture
  git -c gpg.format=ssh -c user.signingKey="$root/key" tag -s v0.2.0 -m fixture
  bash script/render_source_formula.sh 0.2.0 > "$root/glint-source.rb"
  grep -Fq "revision: \"$(git rev-parse HEAD)\"" "$root/glint-source.rb"
  grep -Fq 'tag: "v0.2.0"' "$root/glint-source.rb"
  ruby -c "$root/glint-source.rb"
)
cat > "$root/main.swift" <<'SWIFT'
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let publicKey = try String(contentsOf: root.appendingPathComponent("key.pub"), encoding: .utf8)
let signer = ReleaseSigner(publicKey)!
let repo = root.appendingPathComponent("checkout")
let stage = root.appendingPathComponent("stage")
let version = ReleaseVersion("0.2.0")!
_ = try Installation.checkout(version, signer: signer, repo: repo,
                                       remote: root.appendingPathComponent("origin").absoluteString)
try Installation.run("/bin/bash", ["script/build_and_run.sh", "--stage", stage.path], in: repo, failure: .build)
let app = stage.appendingPathComponent("Glint.app")
try Installation.validate(app, version: version, channel: "source")
precondition(ReleaseSigner.installed(in: app) == signer)
let old = root.appendingPathComponent("Glint.app")
try FileManager.default.copyItem(at: app, to: old)
let prior = try old.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
do {
    try Installation.replaceIfNewer(app, destination: old, version: version, channel: "source", signer: signer)
    fatalError("Source replay accepted")
} catch UpdateFailure.trust {}
let after = try old.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
precondition(prior != nil && prior?.isEqual(after) == true)
try Installation.validate(old, version: version, channel: "source")
print("PASS source replay rejected, installed bundle untouched")
try Installation.swap(app, old)
try Installation.validate(old, version: version, channel: "source")
print("Signed local source, staged build and atomic swap OK")
SWIFT
swiftc -swift-version 6 Sources/GlintUpdates/*.swift "$root/main.swift" -o "$root/check"
"$root/check" "$root"
