#!/usr/bin/env bash
# Read-only verification of a Glint Ed25519 public key and signed release artifacts.
# Never generates, reads, or touches any private key, ~/.ssh, Keychain, or network resource.
set -euo pipefail
export LC_ALL=C

usage() {
  cat >&2 <<'USAGE'
Usage:
  bash Tests/ReleaseChecks/verify_release_signatures.sh \
    --pubkey /path/to/ReleaseKey.pub \
    [--tag vX.Y.Z] \
    [--zip /path/to/Glint-X.Y.Z.zip --sig /path/to/Glint-X.Y.Z.zip.sig] \
    [--app /path/to/Glint.app]
USAGE
  exit 2
}

pubkey=""
tag=""
zip_path=""
sig_path=""
app_path=""

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --pubkey) pubkey="${2:-}"; shift 2 ;;
    --tag) tag="${2:-}"; shift 2 ;;
    --zip) zip_path="${2:-}"; shift 2 ;;
    --sig) sig_path="${2:-}"; shift 2 ;;
    --app) app_path="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown option: $1" >&2; usage ;;
  esac
done

[[ -n "$pubkey" && -f "$pubkey" && ! -L "$pubkey" ]] || { echo "Valid public key file required (--pubkey)." >&2; usage; }
if [[ -n "$zip_path" || -n "$sig_path" ]]; then
  [[ -f "$zip_path" && -f "$sig_path" ]] || { echo "Both --zip and --sig must point to existing files." >&2; exit 2; }
fi

# Reject private key material immediately.
if grep -q 'PRIVATE KEY' "$pubkey"; then
  echo "Refusing input: file appears to contain private key material." >&2
  exit 1
fi

canonical_key="$(
  awk 'NR == 1 && $1 == "ssh-ed25519" && $2 ~ /^[A-Za-z0-9+\/]+$/ && length($2) == 68 { print $1, $2; ok=1 }
       END { if (!ok || NR != 1) exit 1 }' "$pubkey"
)" || {
  echo "Expected a single-line OpenSSH Ed25519 public key." >&2
  exit 1
}

fingerprint="$(printf '%s\n' "$canonical_key" | /usr/bin/ssh-keygen -lf /dev/stdin)"
echo "[OK] Public key valid: $fingerprint"

work="$(mktemp -d "${TMPDIR:-/tmp}/glint-sig-verify.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

if [[ -n "$tag" ]]; then
  [[ "$tag" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || {
    echo "Tag must match vMAJOR.MINOR.PATCH: $tag" >&2
    exit 1
  }
  allowed_git="$work/allowed_git"
  printf 'glint namespaces="git" %s\n' "$canonical_key" > "$allowed_git"
  verified="$(
    git --no-replace-objects \
      -c gpg.ssh.allowedSignersFile="$allowed_git" \
      -c gpg.ssh.program=/usr/bin/ssh-keygen \
      -c gpg.openpgp.program=/usr/bin/false \
      -c gpg.x509.program=/usr/bin/false \
      -c gpg.minTrustLevel=fully \
      verify-tag --format='%(tag) %(*objecttype) %(*objectname)' "refs/tags/$tag"
  )"
  expected_commit="$(git rev-parse "refs/tags/$tag^{commit}")"
  [[ "$verified" == "$tag commit $expected_commit" ]] || {
    echo "Signed tag verification mismatch: got '$verified', expected '$tag commit $expected_commit'" >&2
    exit 1
  }
  echo "[OK] Signed Git tag $tag verified -> commit $expected_commit"
fi

if [[ -n "$zip_path" ]]; then
  allowed_zip="$work/allowed_zip"
  printf 'glint namespaces="glint-archive" %s\n' "$canonical_key" > "$allowed_zip"
  /usr/bin/ssh-keygen -Y verify \
    -f "$allowed_zip" \
    -I glint \
    -n glint-archive \
    -s "$sig_path" < "$zip_path" >/dev/null
  zip_sha="$(shasum -a 256 "$zip_path" | awk '{print $1}')"
  echo "[OK] Archive signature verified (glint-archive): $(basename -- "$zip_path") sha256=$zip_sha"

  sha_file="$zip_path.sha256"
  if [[ -f "$sha_file" ]]; then
    read -r listed_sha _ < "$sha_file"
    [[ "$listed_sha" == "$zip_sha" ]] || { echo "Checksum file mismatch in $sha_file" >&2; exit 1; }
    echo "[OK] Matching checksum file verified: $sha_file"
  fi
fi

if [[ -n "$app_path" ]]; then
  embedded="$app_path/Contents/Resources/ReleaseKey.pub"
  [[ -f "$embedded" && ! -L "$embedded" ]] || { echo "Missing embedded ReleaseKey.pub in $app_path" >&2; exit 1; }
  embedded_key="$(cat "$embedded")"
  [[ "$embedded_key" == "$canonical_key" ]] || {
    echo "Embedded ReleaseKey.pub in $app_path does not match $pubkey" >&2
    exit 1
  }
  codesign --verify --strict --deep --all-architectures "$app_path"
  echo "[OK] Embedded ReleaseKey.pub and code signature verified in $app_path"
fi
