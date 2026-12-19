# Distributing Glint for macOS

[Source installation](../README.md#build-from-source) · [Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) · [Homebrew taps](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)

The ZIP contains an ad hoc signed app without Developer ID or Apple notarization. Gatekeeper may block it. Building packages requires full Xcode. The installed ZIP and Cask use the prebuilt app and update without Xcode.

## v0.2 ZIP and Homebrew Cask

Run `./script/package_zip.sh <new-or-empty-output-directory>` from a clean checkout on a build Mac. The script stages a Release build for Apple Silicon and Intel, checks its ad hoc signature and file list, and produces `Glint-0.2.2.zip`, `Glint-0.2.2.zip.sha256` and `glint.rb`. The archive contains `Glint.app` at its root. The app has bundle identifier `com.aetherix.Glint`, version `0.2.2`, build `5` and installation channel `binary`. Staging leaves installed apps and running processes alone. Published v0.2.2 packages retain their original identifier. Their updater requires an exact match. Preserve existing tags and assets and verify a compatible upgrade path before releasing a build with the new identifier.

Glint v0.2.2 uses the same ZIP from GitHub Releases and from the Cask in `Aetherixdevtr/homebrew-tap/Casks/glint.rb`. The generated Cask fixes the GitHub asset URL and ZIP checksum. Its `auto_updates` setting lets Glint manage in-app updates. The install command is `brew install --cask aetherixdevtr/tap/glint`. A manual ZIP installation extracts `Glint.app` into `/Applications` or `~/Applications`. In-app updates require the app to stay at one of these paths.

### Local archive signing

Glint checks the detached Ed25519 signature `Glint-<version>.zip.sig` in the SSH namespace `glint-archive` before it opens the archive. Verification uses the public key in the installed copy. It then checks the extracted app’s identity, version, channel, code signature and embedded key. Replacement uses the same app path and requires a newer version and build number. The Cask and `.sha256` file use SHA-256 to check the ZIP bytes.

The project pins the public Ed25519 key in `Assets/ReleaseKey.pub` for ZIP and source installs. Its SHA-256 fingerprint is `SHA256:/lx/2Q1frRFIE6oHC2T8TPSygjslx4ASeiLtIvKHMW8`. Compare it with the independently stored fingerprint before releasing. Keep the encrypted private key outside the repository and make a separate encrypted offline backup. A passphrase change keeps the public key valid.

Use a separate temporary key for tests. The following creates and verifies a local test ZIP and signature. It does not publish packages or install Glint.

```sh
set -eu
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
ssh-keygen -q -t ed25519 -N '' -C 'Glint local test' -f "$work/release-key"
GLINT_TEST_PUBLIC_KEY="$work/release-key.pub" ./script/package_zip.sh "$work/base"
archive="$work/base/Glint-0.2.2.zip"
ssh-keygen -Y sign -f "$work/release-key" -n glint-archive "$archive"
printf 'glint namespaces="glint-archive" %s\n' "$(cat "$work/release-key.pub")" > "$work/allowed-signers"
ssh-keygen -Y verify -f "$work/allowed-signers" -I glint -n glint-archive -s "$archive.sig" < "$archive"
```

Use the same temporary key with `GLINT_TEST_VERSION=0.2.3 GLINT_TEST_BUILD=6` to build the higher test version. `bash Tests/PackagingTests/signed-binary.sh` rehearses a signed binary upgrade in temporary directories. Run `swift test`, `swift test -c release` and `bash Tests/PackagingTests/stage.sh` to check both build channels, architecture, app identity and signature. Before public release, verify the first installation and the public key fingerprint independently, test on Apple Silicon and Intel, and check Gatekeeper, preferences, notification permissions and agent callbacks. Initial ZIP and Cask installations establish which key is trusted for later updates.

## v0.2 source installation

Clone the GitHub repository on a Mac with current Swift 6 Command Line Tools and run `./install.sh`. The installer builds the native architecture with `script/build_and_run.sh --stage`, signs it ad hoc and installs `~/Applications/Glint.app` with channel `source`. It refuses to overwrite a copy already there. Disconnect agent integrations before changing the executable path and reconnect them afterwards.

The source updater verifies a signed annotated Git tag named `vMAJOR.MINOR.PATCH` with the installed key. It verifies the signed tag name and direct commit target, checks out that exact commit into a temporary repository and then builds locally. The candidate must carry the same public key. `bash Tests/PackagingTests/signed-source.sh` rehearses this using a local repository and a temporary Ed25519 key. SwiftPM may fetch pinned dependencies during the build. Without an installed release key, Glint can check release metadata and show release notes. App replacement requires a trusted key.

## Legacy v0.1.0 DMG workflow

The published v0.1.0 Community release used an ad hoc signed DMG and a companion SHA-256 file. It was never notarized. The commands below describe the legacy workflow from the corresponding source checkout. The Developer ID workflow is separate from the published Community build.

### Local preview

```sh
swift test -c release
./script/package_dmg.sh --preview
```

The local preview is ad hoc signed. Keep it on the build Mac. The script creates a new staging directory, checks the app’s file list and both architectures, and rejects local build paths. The image contains `Glint.app` and a link to `/Applications`. Packaging never opens Glint, registers it or copies preferences, quota caches or agent settings. The installed app uses the current user’s preferences, including previously granted permissions for that installation identity.

### Community DMG

Run `swift test -c release` and `./script/package_dmg.sh --community` in a clean checkout. The script verifies the ad hoc signature and Hardened Runtime on both architectures, then generates `Glint-<version>-community.dmg` and its matching `.sha256` file. It does not contact Apple for notarization or generate a Homebrew cask.

Check the mounted contents and test installation before publishing. Upload only the community DMG and checksum to the matching GitHub release. Disclose the absence of Developer ID and notarization in the release notes. Verify the published files against the originals.

### Developer ID release

1. Prepare a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with its private key in Keychain. Use `security find-identity -v -p codesigning` to locate its fingerprint.
2. Run `xcrun notarytool store-credentials GlintNotary` interactively to store credentials in Keychain. Keep credentials out of the repository and command history.
3. Confirm the version and build number in `script/build_and_run.sh`. Complete the privacy and integration review. Run the release tests.
4. Set `GLINT_SIGN_IDENTITY` to the certificate’s 40-character SHA-1 fingerprint in the current shell. Run the following command to sign and submit the app and disk image to Apple.

```sh
GLINT_NOTARY_PROFILE=GlintNotary ./script/package_dmg.sh --release
```

The script staples the app ticket before creating the disk image, then signs and notarizes the image and checks Gatekeeper. After successful validation, it writes the DMG, a SHA-256 checksum file and a Homebrew cask into `dist/`. It does not publish them.

### Developer ID publication checklist

- Check the final download on a fresh macOS account. Drag Glint into Applications. Launch the installed app, verify the icon and confirm all services start disabled. Test opt-in, revocation, notifications and hook removal. Confirm no developer tools are required on the test Mac.
- Create a GitHub release tagged `v<version>` for the tested commit. Upload only `Glint-<version>.dmg` and its matching `.sha256` file. Verify the public download matches the checksum.
- For upgrades from a source installation, disconnect hooks before changing paths, quit Glint, then reconnect from the installed copy. Remove hooks before uninstalling.

## Homebrew source releases

For a signed tag containing the source formula template, verify the tag and run
`bash script/render_source_formula.sh 0.X.Y` with the numeric release version. Publish the exact output as `Formula/glint-source.rb` on the main branch of `Aetherixdevtr/homebrew-tap`. The pinned v0.2.0 recipe in this repository is a local prototype. Its installed binaries predate the Homebrew updater.

Use `./install.sh --homebrew` for the preflight and the initial user Applications link. Running `brew install` directly skips Glint's preflight. The app verifies the release tag and compares the tap recipe with the signed template populated with the tag version and direct commit. Only the official HTTPS tap on a clean main branch can be fast-forwarded. Glint runs a targeted Formula upgrade, then checks the active keg, receipt, revision, public key, version and local signature before relaunch. Homebrew manages its own package transactions. Remove the user Applications link when uninstalling this Formula.
