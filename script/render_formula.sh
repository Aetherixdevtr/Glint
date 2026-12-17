#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

usage() {
  echo "Usage: $0 <major.minor.patch> <40-character lowercase commit SHA>" >&2
  exit 2
}

[[ "$#" -eq 2 ]] || usage
version="$1"
commit="$2"
version_pattern='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
[[ "$version" =~ $version_pattern ]] || usage
[[ "$commit" =~ ^[0-9a-f]{40}$ && "$commit" != 0000000000000000000000000000000000000000 ]] || usage

project_dir="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"
template="$project_dir/Formula/glint.rb"
if ! grep -Fq 'tag: "v@GLINT_VERSION@"' "$template" ||
   ! grep -Fq 'revision: "@GLINT_REVISION@"' "$template"; then
  echo 'Glint formula template is missing its release placeholders.' >&2
  exit 1
fi

sed -e '/# GLINT_TEMPLATE_ONLY$/d' \
    -e "s/@GLINT_VERSION@/$version/g" \
    -e "s/@GLINT_REVISION@/$commit/g" "$template"
