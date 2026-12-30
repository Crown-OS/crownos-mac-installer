#!/bin/bash
# Check that a release executable contains the verifier of the distribution
# catalog with the expected key. Without it the app can only use testing.
#
# Usage: code-contains-catalog-key.sh EXECUTABLE   (CROWNOS_CATALOG_PUBLIC_KEY)
set -euo pipefail
fail() { echo "code-contains-catalog-key: $*" >&2; exit 1; }
(( $# == 1 )) && [[ -f $1 ]] || fail "usage: code-contains-catalog-key.sh EXECUTABLE"
[[ ${CROWNOS_CATALOG_PUBLIC_KEY:-} =~ ^[0-9a-f]{64}$ ]] || fail "CROWNOS_CATALOG_PUBLIC_KEY must be 64 lowercase hex digits"
LC_ALL=C grep -aqF -- "$CROWNOS_CATALOG_PUBLIC_KEY" "$1" || fail "$1 has no distribution catalog key"
