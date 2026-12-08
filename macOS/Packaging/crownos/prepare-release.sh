#!/bin/bash
# CrownOS: stage the release directory Packaging/build-app.sh reads, with the
# one CrownOS profile (crownos-desktop). Its descriptor is Release/release.json
# and its trust root is keys/crownos-catalog.ed25519.pub; the catalog itself is
# fetched at install time from the descriptor's testing URL.
set -euo pipefail

(( $# == 1 )) || { echo "usage: prepare-release.sh OUTPUT_DIRECTORY" >&2; exit 64; }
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

mkdir -p "$output/Profiles/$profile"
for directory in "$output" "$output/Profiles/$profile"; do
  cp "$package_directory/Release/release.json" "$directory/release.json"
  cp "$key" "$directory/trust-root.ed25519.pub"
done
echo "prepared $output with profile $profile"
