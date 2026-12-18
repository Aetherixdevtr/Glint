#!/usr/bin/env bash
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
mode="${1:-run}"
usage() {
  echo "Usage: $0 [--verify|--install|--stage <empty-directory>|--zip-stage <empty-directory>|--debug|--logs|--telemetry]" >&2
  exit 2
}
case "$mode" in
  --stage|--zip-stage|--package) [[ "$#" -eq 2 ]] || usage ;;
  run|--verify|--install|--debug|--logs|--telemetry) [[ "$#" -le 1 ]] || usage ;;
  *) usage ;;
esac
if [[ "$mode" == --install ]]; then exec "$project_dir/install.sh"; fi

configuration="${CONFIGURATION:-debug}"
bundle="$project_dir/dist/Glint.app"
bundle_id="com.cetinhasan.Glint"
version="0.2.1"
build_number="4"
channel_plist=""
release_key=""
case "$mode" in
  --stage|--zip-stage|--package)
    configuration=release
    [[ -d "$2" && ! -L "$2" ]] || { echo 'Staging requires an existing directory.' >&2; exit 1; }
    stage="$(cd -- "$2" && pwd -P)"
    shopt -s dotglob nullglob
    stage_files=("$stage"/*)
    shopt -u dotglob nullglob
    [[ -z "${stage_files[0]+present}" ]] || { echo 'Staging directory must be empty.' >&2; exit 1; }
    bundle="$stage/Glint.app"
    bundle_id="com.cetinhasan.Glint.macOS"
    ;;
esac
if [[ "$mode" == --stage ]]; then
  [[ "${GLINT_STAGE_CHANNEL:-source}" == source ]] || { echo 'Invalid Glint installation channel.' >&2; exit 2; }
  channel_plist='<key>GlintInstallChannel</key><string>source</string>'
fi

# Strip comments and reject extra lines or private key files.
read_release_key() {
  awk 'NR == 1 && $1 == "ssh-ed25519" && $2 ~ /^[A-Za-z0-9+\/]+$/ && length($2) == 68 {print $1, $2; ok=1}
       END {if (!ok || NR != 1) exit 1}' "$1"
}

if [[ "$mode" == --zip-stage ]]; then
  channel_plist='<key>GlintInstallChannel</key><string>binary</string>'
  key_file="$project_dir/Assets/ReleaseKey.pub"
  if [[ -n "${GLINT_TEST_PUBLIC_KEY+set}" ]]; then
    key_file="$GLINT_TEST_PUBLIC_KEY"
    [[ -f "$key_file" ]] || { echo 'Missing test public key file.' >&2; exit 2; }
  fi
  if [[ -n "${GLINT_TEST_VERSION+set}${GLINT_TEST_BUILD+set}" ]]; then
    if [[ -z "${GLINT_TEST_PUBLIC_KEY:-}" || "${GLINT_TEST_VERSION:-}" != 0.2.2 || "${GLINT_TEST_BUILD:-}" != 5 ]]; then
      echo 'Version overrides require a test public key and the 0.2.2 build 5 test pair.' >&2
      exit 2
    fi
    version="$GLINT_TEST_VERSION"
    build_number="$GLINT_TEST_BUILD"
  fi
  if [[ -f "$key_file" ]]; then
    if ! release_key="$(read_release_key "$key_file")" ||
       ! printf '%s\n' "$release_key" | /usr/bin/ssh-keygen -lf /dev/stdin >/dev/null; then
      echo 'Expected a single OpenSSH Ed25519 public key.' >&2
      exit 2
    fi
  fi
fi

cd "$project_dir"
binary="$bundle/Contents/MacOS/Glint"
find_glint() {
  ps -axo pid=,comm= | awk -v path="$binary" '$2 == path || substr($0, index($0, "/")) == path { print $1 }'
}
build_args=(-c "$configuration")
case "$mode" in
  --stage)
    architecture="$(uname -m)"
    case "$architecture" in
      arm64|x86_64) ;;
      *) echo 'Unsupported Mac architecture.' >&2; exit 1 ;;
    esac
    build_args+=(--arch "$architecture" --force-resolved-versions)
    ;;
  --zip-stage) build_args+=(--arch arm64 --arch x86_64 --force-resolved-versions) ;;
  --package) build_args+=(--arch arm64 --arch x86_64) ;;
  *)
    # Limit relaunches to this checkout's executable.
    while read -r pid; do
      if [[ -n "$pid" ]]; then kill "$pid"; fi
    done < <(find_glint)
    ;;
esac
swift build "${build_args[@]}" --product Glint
if [[ "$mode" == --stage || "$mode" == --zip-stage || "$mode" == --package ]]; then
  mkdir "$bundle"
  remove_partial_bundle() {
    if [[ "$?" -ne 0 ]]; then rm -rf -- "$bundle"; fi
  }
  trap remove_partial_bundle EXIT
fi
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
  if [[ "$mode" == --stage ]]; then
    # iconutil is shipped with macOS. Source installs do not require Xcode's actool.
    standalone="$(mktemp -d "$PWD/.build/GlintIcon.XXXXXXXX")"
    mv "$iconset" "$standalone/Glint.iconset"
    /usr/bin/iconutil -c icns "$standalone/Glint.iconset" -o "$icon"
    rm -rf -- "$standalone"
    [[ -s "$icon" ]]
  else
    xcrun actool --compile "$bundle/Contents/Resources" --platform macosx --target-device mac \
    --minimum-deployment-target 14.0 --app-icon Glint --output-format human-readable-text \
    --output-partial-info-plist "$PWD/.build/GlintIcons.plist" "$assets"
    [[ -s "$icon" && -s "$catalog" ]]
  fi
  icon_changed=true
fi
if [[ "$mode" == --stage && -f Assets/ReleaseKey.pub ]]; then
  read_release_key Assets/ReleaseKey.pub > "$bundle/Contents/Resources/ReleaseKey.pub"
elif [[ "$mode" == --zip-stage && -n "$release_key" ]]; then
  printf '%s\n' "$release_key" > "$bundle/Contents/Resources/ReleaseKey.pub"
fi
install -m 644 LICENSE "$bundle/Contents/Resources/LICENSE"
install -m 644 .build/checkouts/zstd/LICENSE "$bundle/Contents/Resources/LICENSE-zstd"
install -m 755 "$(swift build "${build_args[@]}" --show-bin-path)/Glint" "$binary"
if [[ "$mode" == --stage ]]; then
  strip -S -x "$binary"
  [[ "$(lipo -archs "$binary")" == "$architecture" ]] ||
    { echo "Expected a $architecture binary." >&2; exit 1; }
elif [[ "$mode" == --zip-stage ]]; then
  strip -S -x "$binary"
  case "$(lipo -archs "$binary")" in
    'arm64 x86_64'|'x86_64 arm64') ;;
    *) echo 'Expected a universal binary.' >&2; exit 1 ;;
  esac
elif [[ "$mode" == --package ]]; then
  strip -S -x "$binary"
  architectures=" $(lipo -archs "$binary") "
  [[ "$architectures" == *" arm64 "* && "$architectures" == *" x86_64 "* ]] ||
    { echo 'Expected a universal binary.' >&2; exit 1; }
fi
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Glint</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleIconFile</key><string>Glint</string>
  $(if [[ "$mode" != --stage ]]; then echo '<key>CFBundleIconName</key><string>Glint</string>'; fi)
  <key>CFBundleName</key><string>Glint</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build_number</string>
  $channel_plist
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSPrefersDisplaySafeAreaCompatibilityMode</key><false/>
</dict></plist>
PLIST
codesign --force --options runtime --sign - "$bundle"
codesign --verify --strict "$bundle"
if [[ "$mode" == --stage || "$mode" == --zip-stage || "$mode" == --package ]]; then exit 0; fi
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
  --verify)
    sleep 1
    pid="$(find_glint)"
    [[ -n "$pid" ]] || { echo "Glint did not launch" >&2; exit 1; }
    ps -p "$pid" -o pid,rss,%cpu,comm
    ;;
  --logs) /usr/bin/log stream --info --predicate 'process == "Glint"' ;;
  --telemetry) /usr/bin/log stream --info --predicate 'subsystem == "com.cetinhasan.Glint"' ;;
esac
