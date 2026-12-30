#!/bin/bash
# Build the signed package of the Intel app. It installs only the app: the app
# has no privileged helper and asks macOS for each change. LAUNCHER.pkg adds the
# CrownUI launcher from Packaging/launcher/build-component.sh.
#
# Usage: build-pkg.sh APP VERSION OUTPUT.pkg [LAUNCHER.pkg]
#        (AURORA_PKG_SIGNING_IDENTITY)
set -euo pipefail
fail() { echo "build-intel-pkg: $*" >&2; exit 1; }
(( $# == 3 || $# == 4 )) || fail "usage: build-pkg.sh APP VERSION OUTPUT.pkg [LAUNCHER.pkg]"
app=$1 version=$2 output=$3 launcher=${4:-}
shared=$(cd "$(dirname "$0")/../../Packaging" && pwd -P)
# shellcheck source=../../Packaging/identity.conf
source "$shared/identity.conf"
: "${AURORA_PKG_SIGNING_IDENTITY:?}"
[[ -d $app && ! -L $app ]] || fail "$app is not an app"
identifier="$INSTALLER_PKG_IDENTIFIER.intel"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/root/Applications"
ditto "$app" "$work/root/Applications/$(basename "$app")"
pkgbuild --analyze --root "$work/root" "$work/component.plist"
# Without this, PackageKit can install over another copy of the bundle.
plutil -replace 0.BundleIsRelocatable -bool false "$work/component.plist"
pkgbuild --root "$work/root" --component-plist "$work/component.plist" --identifier "$identifier" \
  --version "$version" --install-location / --ownership recommended "$work/component.pkg"
packages=(--package "$work/component.pkg")
if [[ -n $launcher ]]; then
  cp "$launcher" "$work/launcher.pkg"
  packages+=(--package "$work/launcher.pkg")
fi
productbuild --synthesize "${packages[@]}" "$work/distribution.xml"
"$shared/pkg/add-must-close" "$work/distribution.xml" "$identifier" "$INSTALLER_APP_IDENTIFIER" \
  "$INSTALLER_LAUNCHER_APP_IDENTIFIER"
"$shared/pkg/limit-to-intel" "$work/distribution.xml" \
  "$(plutil -extract LSMinimumSystemVersion raw -o - "$app/Contents/Info.plist")"
productbuild --distribution "$work/distribution.xml" --package-path "$work" \
  --identifier "$identifier" --version "$version" --sign "$AURORA_PKG_SIGNING_IDENTITY" "$output"
pkgutil --check-signature "$output"
