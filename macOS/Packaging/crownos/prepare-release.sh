#!/bin/bash
# CrownOS: stage the release directory Packaging/build-app.sh reads, with the
# one CrownOS profile (crownos-desktop). Its descriptor is Release/release.json
# and its trust root is keys/crownos-catalog.ed25519.pub; the catalog itself is
# fetched at install time from the descriptor's testing URL.
#
# With --production the descriptor opens on Stable and pins the helper to the
# Developer ID team in AURORA_TEAM_ID. A production app finds its Stable image
# in the CrownOS distribution catalog, not at the descriptor's stable URL.
set -euo pipefail

production=false
if [[ ${1:-} == --production ]]; then
  production=true
  shift
fi
(( $# == 1 )) || { echo "usage: prepare-release.sh [--production] OUTPUT_DIRECTORY" >&2; exit 64; }
package_directory="$({ cd "$(dirname "$0")/../.." && pwd -P; })"
repository_directory="$({ cd "$package_directory/.." && pwd -P; })"
output="$1"
key="$repository_directory/keys/crownos-catalog.ed25519.pub"
profile="crownos-desktop"

[[ -f $key && ! -L $key && $(wc -c <"$key") -eq 32 ]] \
  || { echo "prepare-release: $key must be a 32-byte Ed25519 public key" >&2; exit 1; }
cmp -s "$key" "$package_directory/Release/trust-root.ed25519.pub" \
  || { echo "prepare-release: keys/ and Release/ hold different trust roots;" \
    "copy the key to Release/trust-root.ed25519.pub and regenerate Release/release.json" >&2; exit 1; }

descriptor="$package_directory/Release/release.json"
if [[ $production == true ]]; then
  [[ ${AURORA_TEAM_ID:-} =~ ^[A-Z0-9]{10}$ ]] \
    || { echo "prepare-release: a production release needs AURORA_TEAM_ID" >&2; exit 1; }
  # shellcheck source=../identity.conf
  source "$package_directory/Packaging/identity.conf"
  scratch=$(mktemp -d)
  trap 'rm -rf "$scratch"' EXIT
  descriptor="$scratch/release.json"
  bash "$package_directory/scripts/make-release-descriptor" --public-key "$key" \
    --base-url "$INSTALLER_PUBLIC_BASE/$INSTALLER_STREAM_PATH" --default-channel stable \
    --output "$descriptor" >/dev/null
fi
mkdir -p "$output/Profiles/$profile"
for directory in "$output" "$output/Profiles/$profile"; do
  cp "$descriptor" "$directory/release.json"
  cp "$key" "$directory/trust-root.ed25519.pub"
done
echo "prepared $output with profile $profile"
