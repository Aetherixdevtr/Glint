#!/bin/bash
# Render from the signed release tree, never from an unrelated working copy.
set -euo pipefail
[[ $# == 1 && "$1" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || exit 2
cd "$(dirname "$0")/.."
tag="refs/tags/v$1"
commit=$(git rev-parse --verify "$tag^{commit}")
git show "$commit:Formula/glint-source.rb.in" | sed "s/@VERSION@/$1/g;s/@REVISION@/$commit/g"
