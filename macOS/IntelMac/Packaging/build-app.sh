#!/bin/bash
# Build the CrownOS Installer app for Intel Macs.
#
# Usage: build-app.sh OUTPUT_DIRECTORY
#
# AURORA_APP_SIGNING_IDENTITY selects the certificate; without it the app is an
# ad hoc testing build. A signed build must have CROWNOS_INSTALL_FFI_DIR (the
# x86_64 libinstall_ffi.a) and CROWNOS_CATALOG_PUBLIC_KEY.
#
# The app has the bundle identifier of the Apple silicon app. Each Mac gets only
# one of the two packages, and one identifier always opens the Swift installer.
set -euo pipefail
fail() { echo "build-intel-app: $*" >&2; exit 1; }
(( $# == 1 )) || fail "usage: build-app.sh OUTPUT_DIRECTORY"
packaging=$(cd "$(dirname "$0")" && pwd -P)
package=$(cd "$packaging/.." && pwd -P)
shared=$(cd "$package/../Packaging" && pwd -P)
# shellcheck source=../../Packaging/identity.conf
source "$shared/identity.conf"
mkdir -p "$1"
output=$(cd "$1" && pwd -P)
version=${AURORA_APP_VERSION:-0.1.0}
build_number=${AURORA_APP_BUILD_NUMBER:-1}
identity=${AURORA_APP_SIGNING_IDENTITY:--}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "AURORA_APP_VERSION must be X.Y.Z"
[[ $build_number =~ ^[1-9][0-9]*$ ]] || fail "AURORA_APP_BUILD_NUMBER must be a positive integer"
app="$output/$INSTALLER_APP_NAME.app"
[[ ! -e $app ]] || fail "refusing to overwrite $app"

build=(xcrun swift build --package-path "$package" --configuration release --arch x86_64
  --product IntelMacInstaller)
"${build[@]}"
binary="$("${build[@]}" --show-bin-path)/IntelMacInstaller"
[[ $(lipo -archs "$binary") == x86_64 ]] || fail "the executable is not only for x86_64"
timestamp=(--timestamp=none)
if [[ $identity != "-" ]]; then
  bash "$shared/code-contains-catalog-key.sh" "$binary"
  timestamp=(--timestamp)
fi

contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
install -m 0755 "$binary" "$contents/MacOS/IntelMacInstaller"
xcrun strip -S -x "$contents/MacOS/IntelMacInstaller"
install -m 0644 "$shared/AuroraInstaller.icns" "$contents/Resources/AuroraInstaller.icns"
install -m 0644 "$packaging/Info.plist" "$contents/Info.plist"
set_property() { plutil -replace "$1" -string "$2" "$contents/Info.plist"; }
set_property CFBundleIdentifier "$INSTALLER_APP_IDENTIFIER"
set_property CFBundleName "$INSTALLER_APP_NAME"
set_property CFBundleDisplayName "$INSTALLER_APP_NAME"
set_property CFBundleShortVersionString "$version"
set_property CFBundleVersion "$build_number"
plutil -lint "$contents/Info.plist" >/dev/null
codesign --force --sign "$identity" "${timestamp[@]}" --options runtime "$app"
codesign --verify --deep --strict --verbose=2 "$app"
echo "$app"
