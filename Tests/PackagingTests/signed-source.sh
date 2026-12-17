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
cp -R Assets Sources Tests script Formula Package.swift Package.resolved LICENSE "$root/origin/"
cp "$root/key.pub" "$root/origin/Assets/ReleaseKey.pub"
(
  cd "$root/origin"
  git init -q
  git config user.name Fixture
  git config user.email glint@example.invalid
  git add .
  git commit -qm fixture
  git -c gpg.format=ssh -c user.signingKey="$root/key" tag -s v0.2.0 -m fixture
)
cat > "$root/main.swift" <<'SWIFT'
import Foundation
let root = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let publicKey = try String(contentsOf: root.appendingPathComponent("key.pub"), encoding: .utf8)
let signer = ReleaseSigner(publicKey)!
let repo = root.appendingPathComponent("checkout")
let stage = root.appendingPathComponent("stage")
let version = ReleaseVersion("0.2.0")!
let commit = try Installation.checkout(version, signer: signer, repo: repo,
                                       remote: root.appendingPathComponent("origin").absoluteString)
let formula = try Installation.output("/bin/bash", ["script/render_formula.sh", version.description, commit],
                                      in: repo, failure: .trust)
precondition(String(decoding: formula, as: UTF8.self).contains("revision: \"\(commit)\""))
try Installation.run("/bin/bash", ["script/build_and_run.sh", "--stage", stage.path], in: repo, failure: .build)
let app = stage.appendingPathComponent("Glint.app")
try Installation.validate(app, version: version, channel: "source")
precondition(ReleaseSigner.installed(in: app) == signer)
let old = root.appendingPathComponent("Glint.app")
try FileManager.default.createDirectory(at: old, withIntermediateDirectories: false)
try Installation.swap(app, old)
try Installation.validate(old, version: version, channel: "source")
print("Signed local source, pinned formula, staged build and atomic swap OK")
SWIFT
swiftc -swift-version 6 Sources/GlintUpdates/*.swift "$root/main.swift" -o "$root/check"
"$root/check" "$root"
