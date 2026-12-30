#!/bin/bash
# Notarize and staple a signed installer package, then check that Gatekeeper
# accepts it. Needs the keychain profile of with-apple-notary.sh.
set -euo pipefail
fail() { echo "notarize-pkg: $*" >&2; exit 1; }
(( $# == 1 )) || fail "usage: notarize-pkg.sh /absolute/path/package.pkg"
package=$1
[[ $package == /*.pkg && -f $package && ! -L $package ]] || fail "the package must be an absolute path to a .pkg file"
: "${AURORA_NOTARY_PROFILE:?}" "${AURORA_NOTARY_KEYCHAIN:?}"
[[ ${AURORA_TEAM_ID:-} =~ ^[A-Z0-9]{10}$ ]] || fail "invalid release team"

signature=$(pkgutil --check-signature "$package") || fail "the package has no valid signature"
[[ $signature == *"Developer ID Installer: "*"($AURORA_TEAM_ID)"* ]] \
  || fail "the package is not signed with the Developer ID Installer certificate of $AURORA_TEAM_ID"
[[ $signature == *"trusted timestamp"* ]] || fail "the package signature has no trusted timestamp"

# submit can exit 0 for a rejected package, so read the status.
result=$(xcrun notarytool submit "$package" --keychain-profile "$AURORA_NOTARY_PROFILE" \
  --keychain "$AURORA_NOTARY_KEYCHAIN" --wait --output-format json)
printf '%s\n' "$result"
status=$(printf '%s' "$result" | python3 -c 'import json, sys; print(json.load(sys.stdin)["status"])')
[[ $status == Accepted ]] || fail "Apple did not accept the package: $status"
xcrun stapler staple "$package"
xcrun stapler validate "$package"
spctl --assess --type install --verbose=2 "$package"
