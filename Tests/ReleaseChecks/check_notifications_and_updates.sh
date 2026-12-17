#!/usr/bin/env bash
# Local verification for real macOS Notification Center delivery and updater button prerequisites.
# Never modifies user preferences, never signs or publishes artifacts, and makes no network requests.
set -euo pipefail
export LC_ALL=C

usage() {
  cat >&2 <<'USAGE'
Usage:
  bash Tests/ReleaseChecks/check_notifications_and_updates.sh /path/to/Glint.app [--send-test]

Without --send-test: inspects notification authorization (--check-notifications) and updater metadata only.
With --send-test: delivers a real test banner via macOS Notification Center (--test-notification).
USAGE
  exit 2
}

[[ "$#" -ge 1 && "$#" -le 2 ]] || usage
app="$1"
send_test=false
if [[ "$#" -eq 2 ]]; then
  [[ "$2" == --send-test ]] || usage
  send_test=true
fi

[[ -d "$app" && -x "$app/Contents/MacOS/Glint" && -f "$app/Contents/Info.plist" ]] || {
  echo "Invalid Glint.app bundle: $app" >&2
  exit 1
}

info="$app/Contents/Info.plist"
bin="$app/Contents/MacOS/Glint"
bundle_id="$(plutil -extract CFBundleIdentifier raw "$info" 2>/dev/null || echo "")"
version="$(plutil -extract CFBundleShortVersionString raw "$info" 2>/dev/null || echo "")"
build="$(plutil -extract CFBundleVersion raw "$info" 2>/dev/null || echo "")"
channel="$(plutil -extract GlintInstallChannel raw "$info" 2>/dev/null || echo "")"
real_app="$(cd -- "$(dirname -- "$app")" && pwd -P)/$(basename -- "$app")"
home_app="$HOME/Applications/Glint.app"

echo "==> Bundle & Updater Button Prerequisites"
echo "  Path:       $real_app"
echo "  Bundle ID:  ${bundle_id:-<missing>}"
echo "  Version:    ${version:-<missing>} (build ${build:-<missing>})"
echo "  Channel:    ${channel:-<missing>}"

if [[ "$bundle_id" != com.cetinhasan.Glint.macOS ]]; then
  echo "  [WARN] Bundle ID is not com.cetinhasan.Glint.macOS -> UpdateController treats installation as unmanaged."
fi

if [[ "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "  [OK]   Version is canonical semver -> 'Güncellemeleri denetle' button enabled."
else
  echo "  [WARN] Version '$version' is not semver -> 'Güncellemeleri denetle' button disabled in Settings."
fi

key_path="$app/Contents/Resources/ReleaseKey.pub"
if [[ -f "$key_path" ]]; then
  if awk 'NR == 1 && $1 == "ssh-ed25519" && $2 ~ /^[A-Za-z0-9+\/]+$/ && length($2) == 68 { ok=1 } END { exit !(ok && NR == 1) }' "$key_path" &&
     /usr/bin/ssh-keygen -lf "$key_path" >/dev/null 2>&1; then
    echo "  [OK]   Pinned ReleaseKey.pub present ($(/usr/bin/ssh-keygen -lf "$key_path"))."
  else
    echo "  [FAIL] ReleaseKey.pub exists but is malformed." >&2
    exit 1
  fi
else
  echo "  [INFO] No ReleaseKey.pub inside app -> in-app 'Güncelle' button stays disabled (release notes still work)."
fi

if [[ "$channel" == source && "$real_app" == "$home_app" ]]; then
  echo "  [OK]   Source installation location matches ~/Applications/Glint.app."
elif [[ "$channel" == binary && ! -L "$app" && ( "$real_app" == "/Applications/Glint.app" || "$real_app" == "$home_app" ) ]]; then
  echo "  [OK]   Binary installation location matches allowed Applications folder."
else
  echo "  [INFO] Current bundle path/channel is outside managed locations (expected for staging copies)."
fi

codesign --verify --strict --deep --all-architectures "$app"
echo "  [OK]   codesign --verify --strict --deep --all-architectures passed."

echo ""
echo "==> macOS Notification Center Check"
"$bin" --check-notifications

if [[ "$send_test" == true ]]; then
  echo "==> Sending real test notification via Notification Center"
  "$bin" --test-notification
fi

cat <<'MANUAL'

==> Interactive UI Verification Checklist (manual)
1. Open Settings -> Bildirimler:
   - Toggle 'Kota bildirimleri' ON/OFF and verify 'Düşük kota uyarısı' disables when master is OFF.
   - Click 'Test gönder' and verify banner appears in macOS Notification Center.
   - Verify low-quota / renewal banners after real quota transition or threshold crossing.
2. Open Settings -> Güncellemeler:
   - Confirm version and channel label match above.
   - Toggle 'Her gün otomatik denetle' OFF by default on clean install.
   - Click 'Güncellemeleri denetle' online (expects status update) and offline (expects graceful error wrapped across lines without clipping).
   - When a signed higher version is offered, click 'Güncelle', test 'Daha sonra' (cancel) first, then test 'Şimdi güncelle' on an isolated test copy.
MANUAL
