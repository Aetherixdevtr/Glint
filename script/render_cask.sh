#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
  echo "Usage: $0 <major.minor.patch> <64-character lowercase SHA-256>" >&2
  exit 2
}

[[ "$#" -eq 2 ]] || usage
version="$1"
sha256="$2"
version_pattern='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
[[ "$version" =~ $version_pattern ]] || usage
[[ "$sha256" =~ ^[0-9a-f]{64}$ && ! "$sha256" =~ ^0+$ ]] || usage

project_dir="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
template="$project_dir/Casks/glint.rb"
if ! grep -Fq 'version "@GLINT_VERSION@"' "$template" ||
   ! grep -Fq 'sha256 "@GLINT_SHA256@"' "$template"; then
  echo 'Glint Cask template is missing its release placeholders.' >&2
  exit 1
fi

sed -e '/# GLINT_TEMPLATE_ONLY$/d' \
    -e "s/@GLINT_VERSION@/$version/g" \
    -e "s/@GLINT_SHA256@/$sha256/g" "$template"
