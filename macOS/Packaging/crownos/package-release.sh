#!/bin/bash
# Build, sign and notarize the two release packages. Run it inside
# with-apple-signing.sh and with-apple-notary.sh.
#
# Usage: package-release.sh LIBRARY_ROOT RECOVERY_TEMPLATE OUTPUT_DIRECTORY
#
# LIBRARY_ROOT is the Cargo target directory with libinstall_ffi.a for both
# architectures. AURORA_APP_VERSION and CROWNOS_CATALOG_PUBLIC_KEY are required.
# CROWNOS_LAUNCHER_DIR adds the CrownUI launcher. It has migration-assistant and
# libimpeller.dylib in one directory for each target triple.
# See docs/release.md for the output files.
set -euo pipefail
fail() { echo "package-release: $*" >&2; exit 1; }
(( $# == 3 )) || fail "usage: package-release.sh LIBRARY_ROOT RECOVERY_TEMPLATE OUTPUT_DIRECTORY"
macos=$(cd "$(dirname "$0")/../.." && pwd -P)
cd "$macos"
# shellcheck source=../identity.conf
source Packaging/identity.conf
libraries=$(cd "$1" && pwd -P)
recovery=$(cd "$2" && pwd -P)
mkdir -p "$3"
output=$(cd "$3" && pwd -P)
: "${AURORA_APP_SIGNING_IDENTITY:?}" "${AURORA_PKG_SIGNING_IDENTITY:?}" "${AURORA_NOTARY_PROFILE:?}"
[[ ${AURORA_APP_VERSION:-} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "AURORA_APP_VERSION must be X.Y.Z"
[[ ${CROWNOS_CATALOG_PUBLIC_KEY:-} =~ ^[0-9a-f]{64}$ ]] || fail "CROWNOS_CATALOG_PUBLIC_KEY must be 64 lowercase hex digits"
AURORA_APP_BUILD_NUMBER=$(date -u +%y%m%d%H%M)
export AURORA_APP_BUILD_NUMBER AURORA_ENABLE_OMARCHY=0

library_directory() {
  local directory="$libraries/$1/release"
  [[ -f $directory/libinstall_ffi.a ]] || fail "no libinstall_ffi.a for $1"
  printf '%s\n' "$directory"
}
launcher_component() {
  [[ -n ${CROWNOS_LAUNCHER_DIR:-} ]] || return 0
  local component="$work/launcher-$2.pkg"
  bash Packaging/launcher/build-component.sh "$CROWNOS_LAUNCHER_DIR/$1" "$2" "$component" >&2 \
    || fail "no launcher for $2"
  printf '%s\n' "$component"
}
package_path() { printf '%s/%s-%s-%s.pkg\n' "$output" "$INSTALLER_FILE_STEM" "$AURORA_APP_VERSION" "$1"; }

work=$(mktemp -d "${RUNNER_TEMP:-/private/tmp}/crownos-package.XXXXXX")
trap 'rm -rf "$work"' EXIT

CROWNOS_INSTALL_FFI_DIR=$(library_directory aarch64-apple-darwin)
export CROWNOS_INSTALL_FFI_DIR
bash Packaging/crownos/prepare-release.sh --production "$work/release"
AURORA_RECOVERY_TEMPLATE="$recovery" bash Packaging/build-app.sh "$work/release" "$work/apple-silicon"
app="$work/apple-silicon/$INSTALLER_APP_NAME.app"
bash Packaging/code-contains-catalog-key.sh "$app/Contents/MacOS/AuroraInstaller"
bash Packaging/check-download-size.sh "$app"
bash Packaging/notarize-app.sh "$app"
apple_silicon_package=$(package_path apple-silicon)
launcher=$(launcher_component aarch64-apple-darwin arm64)
bash Packaging/pkg/build-pkg.sh --app "$app" --version "$AURORA_APP_VERSION" --out "$apple_silicon_package" \
  --installer-identity "$AURORA_PKG_SIGNING_IDENTITY" ${launcher:+--launcher-component "$launcher"}
bash Packaging/notarize-pkg.sh "$apple_silicon_package"

CROWNOS_INSTALL_FFI_DIR=$(library_directory x86_64-apple-darwin)
bash IntelMac/Packaging/build-app.sh "$work/mac-intel"
intel_package=$(package_path mac-intel)
launcher=$(launcher_component x86_64-apple-darwin x86_64)
bash IntelMac/Packaging/build-pkg.sh "$work/mac-intel/$INSTALLER_APP_NAME.app" "$AURORA_APP_VERSION" "$intel_package" \
  ${launcher:+"$launcher"}
bash Packaging/notarize-pkg.sh "$intel_package"
