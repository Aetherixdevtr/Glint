#!/bin/bash
# Simulate Apple dialogs without opening System Settings or changing the host.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/script" "$work/bin"
export TRACE="$work/actions"
sed -e "s|/Library/Developer/CommandLineTools|$work/no-clt|g" \
    -e "s|/usr/bin/|$work/bin/|g" -e "s|/usr/sbin/|$work/bin/|g" \
    script/check_tools.sh > "$work/script/check_tools.sh"
cat > "$work/bin/stub" <<'STUB'
#!/bin/bash
case "${0##*/}" in
  xcode-select)
    if [[ "$1" == --install ]]; then echo install >> "$TRACE"; exit 0; fi
    [[ "$CASE" != missing ]] ;;
  xcrun) echo 'Apple Swift version 6.3.2' ;;
  pkgutil) if [[ "$CASE" == outdated ]]; then echo 'version: 26.5'; else echo 'version: 27.3'; fi ;;
  sw_vers) echo 27.2.1 ;;
  open) echo update >> "$TRACE" ;;
esac
STUB
chmod +x "$work/bin/stub"
for tool in xcode-select xcrun pkgutil sw_vers open; do ln -s stub "$work/bin/$tool"; done
for name in missing outdated; do
  if [[ "$name" == outdated ]]; then mkdir "$work/no-clt"; fi
  if CASE="$name" bash "$work/script/check_tools.sh" --homebrew; then exit 1; fi
done
CASE=ready bash "$work/script/check_tools.sh" --homebrew
[[ "$(cat "$TRACE")" == "$(printf 'install\nupdate')" ]]
echo "PASS missing, outdated and ready tools"
