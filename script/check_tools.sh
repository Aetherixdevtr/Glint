#!/bin/bash
# This runs before Homebrew starts its own build checks. No unattended installs.
set -eu
tools=/Library/Developer/CommandLineTools
if [[ -x "$tools/usr/bin/swift" ]]; then
  export DEVELOPER_DIR="$tools"
elif [[ "${1:-}" == --homebrew && ! -d "$tools" ]] || ! /usr/bin/xcode-select -p >/dev/null 2>&1 || ! /usr/bin/xcrun --find swift >/dev/null 2>&1; then
  echo "Glint için Apple Command Line Tools gerekiyor. Kurulumu onayla ve bitince aynı komutu tekrar çalıştır." >&2
  /usr/bin/xcode-select --install || echo "Kurulumu Sistem Ayarları → Yazılım Güncelleme bölümünden dene." >&2
  exit 1
fi

compiler=$(/usr/bin/xcrun swift --version 2>/dev/null || true)
major=$(/usr/bin/sw_vers -productVersion | cut -d. -f1)
clt=$(/usr/sbin/pkgutil --pkg-info com.apple.pkg.CLTools_Executables 2>/dev/null | awk '/^version:/ {split($2,a,"."); print a[1]}' || true)
if [[ ! "$compiler" =~ Swift\ version\ ([6-9]|[1-9][0-9]+)\. ]] ||
   [[ "${1:-}" == --homebrew && -n "$clt" && "$major" -ge 26 && "$clt" -lt "$major" ]]; then
  echo "Command Line Tools sürümünü Yazılım Güncelleme’den güncelle ve kurulumu tekrar başlat." >&2
  /usr/bin/open 'x-apple.systempreferences:com.apple.Software-Update-Settings.extension' || true
  exit 1
fi
