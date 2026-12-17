# Distributing Glint for macOS

[Source installation](../README.md#build-from-source) · [Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) · [Homebrew taps](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)

Run these steps from a clean checkout on a Mac with full Xcode. The build targets Apple Silicon and Intel. Check the release on both before advertising support.

## v0.2 source distribution

The two planned channels build the same Swift package locally. A full Xcode installation is required. No prebuilt v0.2 DMG is planned. Run `swift test`, `swift test -c release` and `bash Tests/PackagingTests/stage.sh` on a clean Mac. Staging never launches Glint. Check the native architecture, version, channel and ad hoc signature on each supported Mac. Ad hoc signing does not authenticate a publisher.

- Git checkout: run `./install.sh`, then open `~/Applications/Glint.app`. The installer refuses to overwrite an existing app. Back up the old copy before moving it. Disconnect agent integrations before changing the executable path and reconnect them afterwards.
- Homebrew: the formula in this repo is a template. It refuses to load until rendered with the verified version and commit. Use the exact output in `Aetherixdevtr/homebrew-tap/Formula/glint.rb`. Test `brew install --build-from-source aetherixdevtr/tap/glint`, `brew test aetherixdevtr/tap/glint`, the `glint` launcher and a real upgrade before announcing support. Never advertise an untested tap.
- Test both update paths from v0.2.0 to a higher test version. Check refusal of wrong identities, invalid releases, offline requests, changed locations and failed builds. Verify existing preferences and agent callbacks. A source upgrade must reject unverified code before invoking the build script.

### Signed source updates

The development tree has no production signing key. GitHub version checks and release notes are available, but in-app installation stays disabled without a trusted public key. Run `swift test --filter signedReleaseRequiresPinnedKeyVersionAndCommit` for adversarial cases and `bash Tests/PackagingTests/signed-source.sh` for the isolated build rehearsal. Both generate temporary Ed25519 keys, use local repositories and remove the temporary directories on exit. No signing identity is stored in Keychain. The Swift package build may download dependencies.

For a future production release, review the initial installation and public key fingerprint independently. The trust boundary is the installed copy. Neither an initial clone nor a manual Homebrew command is authenticated by Glint. Keep the private key outside the project. Only the public key in OpenSSH format belongs at `Assets/ReleaseKey.pub` in the reviewed release commit. The staging script copies the key without its comment before local code signing. Protect the release key separately from GitHub access.

Use a signed annotated Git tag named exactly `vMAJOR.MINOR.PATCH`. The following example is for a maintainer with a separately provisioned signing key. It does not push or publish anything.

```sh
set -eu
version=0.2.0
tag="v$version"
: "${GLINT_SIGNING_KEY:?Set the path to your private SSH release key}"
git -c gpg.format=ssh -c user.signingKey="$GLINT_SIGNING_KEY" tag -s "$tag" -m "Glint $version"
allowed=$(mktemp)
trap 'rm -f "$allowed"' EXIT
printf 'glint namespaces="git" %s\n' "$(cat Assets/ReleaseKey.pub)" > "$allowed"
verified=$(git -c gpg.ssh.allowedSignersFile="$allowed" -c gpg.minTrustLevel=fully \
  -c gpg.openpgp.program=/usr/bin/false -c gpg.x509.program=/usr/bin/false \
  verify-tag --format='%(tag) %(*objecttype) %(*objectname)' "refs/tags/$tag")
commit=$(git rev-parse HEAD)
test "$verified" = "$tag commit $commit"
./script/render_formula.sh "$version" "$commit"
```

The updater verifies the signed name and direct commit target with the installed key before checkout. Unsigned, aliased, malformed, differently signed or downgraded releases are rejected. It checks out the verified commit by ID. A change of public key requires a separately trusted manual installation. For Homebrew the app checks the updated tap formula against the formula rendered from that commit before invoking the upgrade. Homebrew itself and the local tap remain trusted dependencies. Homebrew controls replacement and recovery. Only the source installer swaps directories atomically.

## Legacy v0.1 DMG workflow

The instructions below describe the legacy binary packaging scripts only.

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
- Copy the generated `dist/glint.rb` to `Casks/glint.rb` in a dedicated Homebrew tap. Check version, URL and checksum. Test the cask against the published DMG before listing an install command in the README.
- For upgrades from a source installation, disconnect hooks before changing paths, quit Glint, then reconnect from the installed copy. Remove hooks before uninstalling.
