# Distributing Glint for macOS

[Source installation](../README.md#build-from-source) · [Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) · [Homebrew taps](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)

Run these steps from a clean checkout on a Mac with full Xcode. The build targets Apple Silicon and Intel. Check the release on both before advertising support.

## Local preview

```sh
swift test -c release
./script/package_dmg.sh --preview
```

The local preview is ad hoc signed. Keep it on the build Mac. The script creates a new staging directory, checks the app’s file list and both architectures, and rejects local build paths. The image contains `Glint.app` and a link to `/Applications`. Packaging never opens Glint, registers it or copies preferences, quota caches or agent settings. The installed app uses the current user’s preferences, including previously granted permissions for that installation identity.

## Community DMG

Run `swift test -c release` and `./script/package_dmg.sh --community` in a clean checkout. The script verifies the ad hoc signature and Hardened Runtime on both architectures, then generates `Glint-<version>-community.dmg` and its matching `.sha256` file. It does not contact Apple for notarization or generate a Homebrew cask.

Check the mounted contents and test installation before publishing. Upload only the community DMG and checksum to the matching GitHub release. Disclose the absence of Developer ID and notarization in the release notes. Verify the published files against the originals.

## Developer ID release

1. Prepare a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with its private key in Keychain. Use `security find-identity -v -p codesigning` to locate its fingerprint.
2. Run `xcrun notarytool store-credentials GlintNotary` interactively to store credentials in Keychain. Keep credentials out of the repository and command history.
3. Confirm the version and build number in `script/build_and_run.sh`. Complete the privacy and integration review. Run the release tests.
4. Set `GLINT_SIGN_IDENTITY` to the certificate’s 40-character SHA-1 fingerprint in the current shell. Run the following command to sign and submit the app and disk image to Apple.

```sh
GLINT_NOTARY_PROFILE=GlintNotary ./script/package_dmg.sh --release
```

The script staples the app ticket before creating the disk image, then signs and notarizes the image and checks Gatekeeper. After successful validation, it writes the DMG, a SHA-256 checksum file and a Homebrew cask into `dist/`. It does not publish them.

## Developer ID publication checklist

- Check the final download on a fresh macOS account. Drag Glint into Applications. Launch the installed app, verify the icon and confirm all services start disabled. Test opt-in, revocation, notifications and hook removal. Confirm no developer tools are required on the test Mac.
- Create a GitHub release tagged `v<version>` for the tested commit. Upload only `Glint-<version>.dmg` and its matching `.sha256` file. Verify the public download matches the checksum.
- Copy the generated `dist/glint.rb` to `Casks/glint.rb` in a dedicated Homebrew tap. Check version, URL and checksum. Test the cask against the published DMG before listing an install command in the README.
- For upgrades from a source installation, disconnect hooks before changing paths, quit Glint, then reconnect from the installed copy. Remove hooks before uninstalling.
