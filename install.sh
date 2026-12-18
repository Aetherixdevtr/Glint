#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -gt 1 || ( "$#" -eq 1 && "$1" != --homebrew ) ]]; then
  echo "Usage: $0 [--homebrew]" >&2
  exit 2
fi

project_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
if [[ "${1:-}" == --homebrew ]]; then
  /bin/bash "$project_dir/script/check_tools.sh" --homebrew
  brew_bin="$(command -v brew || true)"
  if [[ -z "$brew_bin" ]]; then
    echo "Homebrew bulunamadı. https://brew.sh üzerinden kur veya ./install.sh kullan." >&2
    exit 1
  fi
  if [[ -e /Applications/Glint.app || -L /Applications/Glint.app || -e "$HOME/Applications/Glint.app" || -L "$HOME/Applications/Glint.app" ]]; then
    echo "Glint zaten kurulu. Önce mevcut kopyayı kontrol et." >&2
    exit 1
  fi
  "$brew_bin" install --formula aetherixdevtr/tap/glint-source
  app="$("$brew_bin" --prefix aetherixdevtr/tap/glint-source)/Glint.app"
  [[ -x "$app/Contents/MacOS/Glint" ]]
  mkdir -p "$HOME/Applications"
  ln -s "$app" "$HOME/Applications/Glint.app"
  echo "Glint kuruldu. Uygulamalar klasöründen veya glint komutuyla açabilirsin."
  exit 0
fi
applications="$HOME/Applications"
destination="$applications/Glint.app"
if [[ -e "$destination" || -L "$destination" ]]; then
  echo "Installation stopped. $destination already exists." >&2
  exit 1
fi

source "$project_dir/script/check_tools.sh"
mkdir -p "$applications"
stage="$(mktemp -d "$applications/.glint-install.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
GLINT_STAGE_CHANNEL=source "$project_dir/script/build_and_run.sh" --stage "$stage"

# Use the parent directory so mv never treats an existing Glint.app as an installation directory.
mv -n "$stage/Glint.app" "$applications/"
if [[ -e "$stage/Glint.app" ]]; then
  echo "Installation stopped. $destination already exists." >&2
  exit 1
fi
printf 'Installed %s\n' "$destination"
