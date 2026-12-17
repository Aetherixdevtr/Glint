#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -ne 0 ]]; then
  echo "Usage: $0" >&2
  exit 2
fi

project_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
applications="$HOME/Applications"
destination="$applications/Glint.app"
if [[ -e "$destination" || -L "$destination" ]]; then
  echo "Installation stopped. $destination already exists." >&2
  exit 1
fi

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
