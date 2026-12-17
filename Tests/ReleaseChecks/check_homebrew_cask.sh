#!/usr/bin/env bash
# End-to-end local Homebrew Cask installation rehearsal in an isolated --appdir and temporary tap.
# Never modifies /Applications/Glint.app, uses a new local tap, and cleans up on exit.
set -euo pipefail
export LC_ALL=C

usage() {
  cat >&2 <<'USAGE'
Usage:
  bash Tests/ReleaseChecks/check_homebrew_cask.sh [--package-dir /path/to/packaged-zip-dir]

If --package-dir is omitted, runs script/package_zip.sh into a temporary directory first.
USAGE
  exit 2
}

package_dir=""
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --package-dir) package_dir="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown option: $1" >&2; usage ;;
  esac
done

command -v brew >/dev/null 2>&1 || { echo "Homebrew (brew) is not installed." >&2; exit 1; }

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_ANALYTICS=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
export HOMEBREW_NO_ENV_HINTS=1

room="$(brew --prefix)/Caskroom/glint"
if [[ -e "$room" || -L "$room" ]] || brew list --cask -1 | grep -qx glint; then
  echo "Refusing to run: a 'glint' Homebrew Cask is already installed on this Mac." >&2
  echo "Run this check on a clean Homebrew state to avoid touching your live installation." >&2
  exit 1
fi

project_dir="$(cd -- "$(dirname -- "$0")/../.." && pwd -P)"
work="$(mktemp -d "${TMPDIR:-/tmp}/glint-cask-test.XXXXXXXX")"
tap_name="glintlocal/casktest$(uuidgen | tr -d '-' | tr A-Z a-z)"
installed_cask=false
tapped=false

cleanup() {
  if [[ "$installed_cask" == true ]]; then
    brew uninstall --cask "$tap_name/glint" >/dev/null 2>&1 || true
  fi
  if [[ "$tapped" == true ]]; then
    brew untap "$tap_name" || echo "Cleanup needed for $tap_name" >&2
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT

# 1. Confirm the raw template refuses to load directly.
grep -Fq '# GLINT_TEMPLATE_ONLY' "$project_dir/Casks/glint.rb"
grep -Fq 'raise ' "$project_dir/Casks/glint.rb"

# 2. Obtain or build the packaged ZIP, checksum, and rendered Cask.
if [[ -z "$package_dir" ]]; then
  package_dir="$work/dist"
  "$project_dir/script/package_zip.sh" "$package_dir"
fi

cask_file="$package_dir/glint.rb"
[[ -f "$cask_file" ]] || { echo "Missing rendered cask: $cask_file" >&2; exit 1; }
if grep -Eq '@GLINT_VERSION@|@GLINT_SHA256@|GLINT_TEMPLATE_ONLY' "$cask_file"; then
  echo "Rendered Cask still contains template placeholders." >&2
  exit 1
fi
grep -Fq 'url "https://github.com/Aetherixdevtr/Glint/releases/download/v#{version}/Glint-#{version}.zip"' "$cask_file"

version="$(sed -n 's/^[[:space:]]*version "\([^"]*\)"/\1/p' "$cask_file")"
sha256="$(sed -n 's/^[[:space:]]*sha256 "\([^"]*\)"/\1/p' "$cask_file")"
[[ -n "$version" && "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid version or sha256 in $cask_file" >&2; exit 1; }

zip_file="$package_dir/Glint-$version.zip"
[[ -f "$zip_file" ]] || { echo "Missing archive: $zip_file" >&2; exit 1; }
actual_sha="$(shasum -a 256 "$zip_file" | awk '{print $1}')"
[[ "$actual_sha" == "$sha256" ]] || { echo "SHA-256 mismatch: cask=$sha256 actual=$actual_sha" >&2; exit 1; }

# 3. Create an isolated local tap pointing solely to the local file:// archive.
tap_repo="$work/tap"
mkdir -p "$tap_repo/Casks" "$work/Applications"
zip_abs="$work/Glint-$version.zip"
cp "$zip_file" "$zip_abs"
cmp "$cask_file" <("$project_dir/script/render_cask.sh" "$version" "$sha256")
sed "s|url \"https://github.com/Aetherixdevtr/Glint/releases/download/v#{version}/Glint-#{version}.zip\"|url \"file://$zip_abs\"|" \
  "$cask_file" > "$tap_repo/Casks/glint.rb"

(
  cd "$tap_repo"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  git init -q
  git config user.name "Glint Cask Test"
  git config user.email "glint-test@example.invalid"
  git add Casks/glint.rb
  git commit -qm "Local cask fixture for $version"
)

brew tap "$tap_name" "$tap_repo"
tapped=true

# 4. Install via Homebrew into isolated --appdir (never touching /Applications).
brew install --cask --appdir="$work/Applications" "$tap_name/glint"
installed_cask=true

app="$work/Applications/Glint.app"
info="$app/Contents/Info.plist"
[[ -d "$app" && ! -L "$app" ]] || { echo "Installed Glint.app missing or is a symlink." >&2; exit 1; }
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.cetinhasan.Glint.macOS ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == "$version" ]]
[[ "$(plutil -extract GlintInstallChannel raw "$info")" == binary ]]
codesign --verify --strict --deep --all-architectures "$app"
archs=" $(lipo -archs "$app/Contents/MacOS/Glint") "
[[ "$archs" == *" arm64 "* && "$archs" == *" x86_64 "* ]]

# 5. Verify clean uninstall removes the isolated bundle.
brew uninstall --cask "$tap_name/glint"
installed_cask=false
[[ ! -e "$app" ]] || { echo "Uninstall left $app behind." >&2; exit 1; }

brew untap "$tap_name"
tapped=false
[[ ! -e "$room" && ! -L "$room" ]] || { echo "Caskroom entry still present" >&2; exit 1; }
echo "Isolated Homebrew local Cask rehearsal OK for Glint $version ($sha256)."
