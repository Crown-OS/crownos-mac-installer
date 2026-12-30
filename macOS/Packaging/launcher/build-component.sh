#!/bin/bash
# Make the app and the component package of the CrownUI launcher. The launcher
# checks the signed catalog and then opens the Swift installer by its bundle
# identifier. It has its own identifier, no helper and no privileges.
#
# Usage: build-component.sh BUILD_DIRECTORY ARCHITECTURE OUTPUT.pkg
#
# BUILD_DIRECTORY has migration-assistant and libimpeller.dylib for that
# architecture (arm64 or x86_64). AURORA_APP_SIGNING_IDENTITY,
# AURORA_APP_VERSION and CROWNOS_CATALOG_PUBLIC_KEY are required.
set -euo pipefail
fail() { echo "build-launcher: $*" >&2; exit 1; }
(( $# == 3 )) || fail "usage: build-component.sh BUILD_DIRECTORY ARCHITECTURE OUTPUT.pkg"
build=$1 architecture=$2 output=$3
launcher=$(cd "$(dirname "$0")" && pwd -P)
packaging=$(dirname "$launcher")
# shellcheck source=../identity.conf
source "$packaging/identity.conf"
: "${AURORA_APP_SIGNING_IDENTITY:?}" "${AURORA_APP_VERSION:?}"
[[ $AURORA_APP_SIGNING_IDENTITY != "-" ]] || fail "the launcher needs a release signature"
for file in migration-assistant libimpeller.dylib; do
  [[ -f $build/$file && ! -L $build/$file ]] || fail "$build has no $file"
  [[ $(lipo -archs "$build/$file") == "$architecture" ]] || fail "$file is not only for $architecture"
done
bash "$packaging/code-contains-catalog-key.sh" "$build/migration-assistant"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
app="$work/root/Applications/$INSTALLER_LAUNCHER_APP_NAME.app"
contents="$app/Contents"
executable="$contents/MacOS/migration-assistant"
library="$contents/Frameworks/libimpeller.dylib"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
install -m 0755 "$build/migration-assistant" "$executable"
install -m 0755 "$build/libimpeller.dylib" "$library"
install -m 0644 "$packaging/AuroraInstaller.icns" "$contents/Resources/AuroraInstaller.icns"
install -m 0644 "$launcher/Info.plist" "$contents/Info.plist"
set_property() { plutil -replace "$1" -string "$2" "$contents/Info.plist"; }
set_property CFBundleIdentifier "$INSTALLER_LAUNCHER_APP_IDENTIFIER"
set_property CFBundleName "$INSTALLER_LAUNCHER_APP_NAME"
set_property CFBundleDisplayName "$INSTALLER_LAUNCHER_APP_NAME"
set_property CFBundleShortVersionString "$AURORA_APP_VERSION"
set_property CFBundleVersion "${AURORA_APP_BUILD_NUMBER:-1}"
plutil -lint "$contents/Info.plist" >/dev/null

# The library names itself ./libimpeller.dylib, which would load from the
# current directory.
install_name_tool -change ./libimpeller.dylib @executable_path/../Frameworks/libimpeller.dylib "$executable"
while read -r dependency _; do
  case $dependency in
    /System/Library/* | /usr/lib/* | @executable_path/../Frameworks/libimpeller.dylib) ;;
    *) fail "the launcher loads code from outside its bundle: $dependency" ;;
  esac
done < <(otool -L "$executable" | tail -n +2)
for code in "$library" "$app"; do
  codesign --force --sign "$AURORA_APP_SIGNING_IDENTITY" --timestamp --options runtime "$code"
done
codesign --verify --deep --strict --verbose=2 "$app"

pkgbuild --analyze --root "$work/root" "$work/component.plist"
# Without this, PackageKit can install over another copy of the bundle.
plutil -replace 0.BundleIsRelocatable -bool false "$work/component.plist"
pkgbuild --root "$work/root" --component-plist "$work/component.plist" \
  --identifier "$INSTALLER_PKG_IDENTIFIER.launcher" --version "$AURORA_APP_VERSION" \
  --install-location / --ownership recommended "$output"
