#!/bin/bash
# Each run launches only isolated copies. The old and new builds use matching instrumentation.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:?Usage: measure_resources.sh new-output-directory}"
mkdir "$out"
for version in old new; do
    bash Tests/MacChecks/measure.sh "$out/$version" "$version"
done
python3 Tests/MacChecks/compare.py "$out/old" "$out/new"
