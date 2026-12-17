#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

if [[ "$#" -ne 1 || -z "$1" ]]; then
  echo "Usage: $0 <new-or-empty-output-directory>" >&2
  exit 2
fi
project_dir="$(cd -- "$(dirname -- "$0")/.." && pwd -P)"

[[ ! -L "$1" ]] || { echo 'Output directory must not be a symbolic link.' >&2; exit 1; }
mkdir -p -- "$1"
output="$(cd -- "$1" && pwd -P)"
shopt -s dotglob nullglob
output_files=("$output"/*)
shopt -u dotglob nullglob
[[ -z "${output_files[0]+present}" ]] || { echo 'Output directory must be empty.' >&2; exit 1; }

work="$output/.glint-zip"
mkdir -m 700 "$work"
trap 'rm -rf -- "$work"' EXIT
stage="$work/stage"
mkdir "$stage"
app="$stage/Glint.app"
"$project_dir/script/build_and_run.sh" --zip-stage "$stage"

info="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$info")"
if [[ ! -f "$app/Contents/Resources/ReleaseKey.pub" ]]; then
  echo 'Local preview only: no release key. In-app installation is disabled.' >&2
fi
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.cetinhasan.Glint.macOS ]]
[[ "$(plutil -extract GlintInstallChannel raw "$info")" == binary ]]
codesign --verify --strict --all-architectures "$app"
for architecture in arm64 x86_64; do
  signature="$(codesign --display --arch "$architecture" --verbose=4 "$app" 2>&1)"
  grep -q '^Signature=adhoc$' <<< "$signature"
  grep -Eq '[(,]runtime[),]' <<< "$signature"
done

cat > "$work/expected" <<'FILES'
Glint.app/
Glint.app/Contents/
Glint.app/Contents/Info.plist
Glint.app/Contents/MacOS/
Glint.app/Contents/MacOS/Glint
Glint.app/Contents/Resources/
Glint.app/Contents/Resources/Assets.car
Glint.app/Contents/Resources/Glint.icns
Glint.app/Contents/Resources/LICENSE
Glint.app/Contents/Resources/LICENSE-zstd
Glint.app/Contents/_CodeSignature/
Glint.app/Contents/_CodeSignature/CodeResources
FILES
if [[ -f "$app/Contents/Resources/ReleaseKey.pub" ]]; then
  printf '%s\n' 'Glint.app/Contents/Resources/ReleaseKey.pub' >> "$work/expected"
fi
sort -o "$work/expected" "$work/expected"
[[ -z "$(find "$app" ! -type d ! -type f -print)" ]]
(cd "$stage" && find Glint.app -type d -exec printf '%s/\n' {} + -o -type f -print) | sort > "$work/bundle-files"
diff -u "$work/expected" "$work/bundle-files"

path_check=0
grep -arFl -e "$HOME/" -e "$project_dir/" -e '/private/var/folders/' "$app" || path_check=$?
if [[ "$path_check" -ne 1 ]]; then
  echo 'Local build paths found in the app, or the path check failed.' >&2
  exit 1
fi

archive="Glint-$version.zip"
/usr/bin/ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$work/$archive"
/usr/bin/zipinfo -1 "$work/$archive" | sort > "$work/archive-files"
diff -u "$work/expected" "$work/archive-files"
(cd "$work" && shasum -a 256 "$archive") > "$work/$archive.sha256"
read -r checksum _ < "$work/$archive.sha256"
"$project_dir/script/render_cask.sh" "$version" "$checksum" > "$work/glint.rb"

for artifact in "$archive" "$archive.sha256" glint.rb; do
  mv -n "$work/$artifact" "$output/"
  [[ ! -e "$work/$artifact" ]] || { echo "Output already exists: $artifact" >&2; exit 1; }
done
printf 'Packaged %s\n' "$output/$archive"
