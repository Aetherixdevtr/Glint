#!/usr/bin/env bash
# Build in a new directory. Only --release can submit artifacts to Apple.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-}
case "$mode" in
  --preview|--community) ;;
  --release)
    : "${GLINT_SIGN_IDENTITY:?Set the SHA-1 of a Developer ID Application identity}"
    : "${GLINT_NOTARY_PROFILE:?Set the name of the notarytool Keychain profile}"
    [[ "$GLINT_SIGN_IDENTITY" =~ ^[0-9A-Fa-f]{40}$ ]] || exit 1
    security find-identity -v -p codesigning |
      grep -Ei "^[[:space:]]*[0-9]+\) $GLINT_SIGN_IDENTITY \"Developer ID Application:" >/dev/null ||
      { echo "Developer ID Application identity unavailable." >&2; exit 1; }
    ;;
  *) echo "Usage: $0 --preview | --community | --release" >&2; exit 2 ;;
esac

mkdir -p .build dist
work=$(mktemp -d "$PWD/.build/glint-dmg.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/root"
mkdir "$stage"
app="$stage/Glint.app"
./script/build_and_run.sh --package "$stage"
info="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$info")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.cetinhasan.Glint.macOS ]]

# Fail closed if a future change bundles local configuration, links or extra files.
(cd "$app" && find . ! -type d -print | LC_ALL=C sort) > "$work/files"
diff -u - "$work/files" <<'FILES'
./Contents/Info.plist
./Contents/MacOS/Glint
./Contents/Resources/Assets.car
./Contents/Resources/Glint.icns
./Contents/Resources/LICENSE
./Contents/Resources/LICENSE-zstd
./Contents/_CodeSignature/CodeResources
FILES
[[ -z "$(find "$app" -type l -print)" ]]
if LC_ALL=C grep -arFl -e "$HOME/" -e "$PWD/" -e '/private/var/folders/' "$app"; then
  echo "Local build paths found in the app." >&2
  exit 1
fi

notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$GLINT_NOTARY_PROFILE" --wait
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}

base="Glint-$version"
if [[ "$mode" == --community ]]; then
  base="$base-community"
  codesign --verify --strict --all-architectures "$app"
  for arch in arm64 x86_64; do
    details=$(codesign --display --arch "$arch" --verbose=4 "$app" 2>&1)
    grep -q '^Signature=adhoc' <<< "$details"
    grep -Eq '[(,]runtime[),]' <<< "$details"
  done
elif [[ "$mode" == --preview ]]; then
  base="$base-local-preview"
fi
if [[ "$mode" != --preview && ( -e "dist/$base.dmg" || -e "dist/$base.dmg.sha256" ) ]]; then
  echo "Release already exists." >&2
  exit 1
fi
if [[ "$mode" == --release ]]; then
  codesign --force --options runtime --timestamp --sign "$GLINT_SIGN_IDENTITY" "$app"
  codesign --verify --strict "$app"
  ditto -c -k --keepParent "$app" "$work/Glint.zip"
  notarize "$work/Glint.zip" "$app"
  bash script/check_release.sh "$app"
fi

ln -s /Applications "$stage/Applications"
image="$work/$base.dmg"
hdiutil create -quiet -fs HFS+ -volname Glint -srcfolder "$stage" -format UDZO "$image"
if [[ "$mode" == --release ]]; then
  codesign --timestamp --sign "$GLINT_SIGN_IDENTITY" "$image"
  notarize "$image" "$image"
  codesign --verify --strict "$image"
  spctl --assess --type open --context context:primary-signature -vv "$image"
fi
hdiutil verify -quiet "$image"
checksum=$(shasum -a 256 "$image" | awk '{print $1}')
if [[ "$mode" == --release ]]; then
  cat > "$work/glint.rb" <<CASK
cask "glint" do
  version "$version"
  sha256 "$checksum"

  url "https://github.com/Aetherixdevtr/Glint/releases/download/v#{version}/Glint-#{version}.dmg"
  name "Glint"
  desc "Track AI usage limits and agent activity in the Mac notch"
  homepage "https://github.com/Aetherixdevtr/Glint"

  depends_on macos: ">= :sonoma"

  app "Glint.app"
end
CASK
  mv "$work/glint.rb" dist/glint.rb
elif [[ "$mode" == --community ]]; then
  echo "Community build with ad hoc signing. No Developer ID or Apple notarization."
else
  echo "Local ad hoc preview only. Do not distribute."
fi
mv "$image" "dist/$base.dmg"
printf '%s  %s.dmg\n' "$checksum" "$base" > "dist/$base.dmg.sha256"
echo "dist/$base.dmg"
