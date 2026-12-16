#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
case "$mode" in
  run|--verify|--install|--debug|--logs|--telemetry) ;;
  *) echo "Usage: $0 [--verify|--install|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
config="${CONFIGURATION:-debug}"
bundle="$PWD/dist/Glint.app"
bundle_id="com.cetinhasan.Glint"
if [[ "$mode" == --install ]]; then
  config=release
  destination="$HOME/Applications/Glint.app"
  if [[ -e "$destination" || -L "$destination" ]]; then
    echo "Installation stopped. $destination already exists." >&2
    exit 1
  fi
  mkdir -p "$HOME/Applications"
  staging="$(mktemp -d "$HOME/Applications/.glint-install.XXXXXXXX")"
  trap 'rm -rf "$staging"' EXIT
  bundle="$staging/Glint.app"
  bundle_id="com.cetinhasan.Glint.macOS"
fi
binary="$bundle/Contents/MacOS/Glint"
# Limit relaunches to this checkout's executable.
find_glint() {
  ps -axo pid=,comm= | awk -v path="$binary" '$2 == path || substr($0, index($0, "/")) == path { print $1 }'
}
while read -r pid; do
  if [[ -n "$pid" ]]; then kill "$pid"; fi
done < <(find_glint)
swift build -c "$config" --product Glint
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
icon="$bundle/Contents/Resources/Glint.icns"
catalog="$bundle/Contents/Resources/Assets.car"
icon_changed=false
if [[ ! -s "$icon" || ! -s "$catalog" || Assets/Glint.png -nt "$catalog" || Assets/AppIcon.json -nt "$catalog" || "$0" -nt "$catalog" ]]; then
  assets="$PWD/.build/GlintIcons.xcassets"
  iconset="$assets/Glint.appiconset"
  mkdir -p "$iconset"
  printf '%s\n' '{"info":{"version":1,"author":"xcode"}}' > "$assets/Contents.json"
  cp Assets/AppIcon.json "$iconset/Contents.json"
  for points in 16 32 128 256 512; do
    sips -z "$points" "$points" Assets/Glint.png --out "$iconset/icon_${points}x${points}.png" >/dev/null
    pixels=$((points * 2))
    sips -z "$pixels" "$pixels" Assets/Glint.png --out "$iconset/icon_${points}x${points}@2x.png" >/dev/null
  done
  xcrun actool --compile "$bundle/Contents/Resources" --platform macosx --target-device mac \
    --minimum-deployment-target 14.0 --app-icon Glint --output-format human-readable-text \
    --output-partial-info-plist "$PWD/.build/GlintIcons.plist" "$assets"
  [[ -s "$icon" && -s "$catalog" ]]
  icon_changed=true
fi
cp LICENSE "$bundle/Contents/Resources/LICENSE"
install -m 644 .build/checkouts/zstd/LICENSE "$bundle/Contents/Resources/LICENSE-zstd"
cp "$(swift build -c "$config" --show-bin-path)/Glint" "$binary"
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Glint</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleIconFile</key><string>Glint</string>
  <key>CFBundleIconName</key><string>Glint</string>
  <key>CFBundleName</key><string>Glint</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSPrefersDisplaySafeAreaCompatibilityMode</key><false/>
</dict></plist>
PLIST
codesign --force --options runtime --sign - "$bundle"
codesign --verify --strict "$bundle"
if [[ "$mode" == --install ]]; then
  [[ ! -e "$destination" && ! -L "$destination" ]]
  mv -n "$bundle" "$destination"
  [[ ! -e "$bundle" ]]
  bundle="$destination"
  binary="$bundle/Contents/MacOS/Glint"
fi
# In-place rebuilds can leave Launch Services showing the old placeholder.
if [[ "$icon_changed" == true ]]; then
  touch "$bundle"
  register="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [[ -x "$register" ]]; then
    "$register" -f "$bundle" || echo "Could not refresh Glint's app icon registration." >&2
  fi
fi
if [[ "$mode" == --debug ]]; then exec lldb -- "$binary"; fi
/usr/bin/open -gn "$bundle"
case "$mode" in
  --verify|--install)
    sleep 1
    pid="$(find_glint)"
    [[ -n "$pid" ]] || { echo "Glint did not launch" >&2; exit 1; }
    ps -p "$pid" -o pid,rss,%cpu,comm
    ;;
  --logs) /usr/bin/log stream --info --predicate 'process == "Glint"' ;;
  --telemetry) /usr/bin/log stream --info --predicate 'subsystem == "com.cetinhasan.Glint"' ;;
esac
