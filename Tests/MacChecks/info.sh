#!/bin/bash
# Minimal metadata for instrumented, temporary copies. Never ship these bundles.
set -euo pipefail
info="$1/Contents/Info.plist"
[[ ! -e "$info" && ! -L "$info" ]]
plutil -create xml1 "$info"
plutil -insert CFBundleIdentifier -string com.cetinhasan.Glint.macOS "$info"
plutil -insert CFBundleExecutable -string Glint "$info"
plutil -insert CFBundleName -string Glint "$info"
plutil -insert CFBundlePackageType -string APPL "$info"
plutil -insert CFBundleShortVersionString -string 0.2.0 "$info"
plutil -insert CFBundleVersion -string 3 "$info"
plutil -insert LSUIElement -bool true "$info"
plutil -insert GlintInstallChannel -string binary "$info"
