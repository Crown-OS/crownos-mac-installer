# CrownOS Installer

CrownOS Installer puts CrownOS on a Mac, next to macOS. On an Apple Silicon Mac it installs Aurora's stock Aurora Alarm minimal image, unchanged, and a thin CrownOS layer that sets up the CrownOS desktop on first boot.

Based on the Aurora Installer by Aurora Silicon (MIT). Not provided or endorsed by Aurora Silicon. The original license and provenance files are kept in this repository.

## Install

There are two kinds of builds:

| Build | Signature | Channel | Macs |
| --- | --- | --- | --- |
| Release `v<version>` | Developer ID, notarized by Apple | Stable, from the signed CrownOS distribution catalog | Apple silicon and Intel models that the catalog lists |
| Testing `app-<number>` | Ad hoc, no Apple Developer ID | Testing | Apple silicon |

**Release:** download the `.pkg` for your Mac from [Releases](https://github.com/Crown-OS/crownos-mac-installer/releases) and open it. There is no release yet. A release needs the qualification of each Mac model first. For an Intel Mac, read [Install CrownOS beside macOS on an Intel Mac](macOS/docs/intel-mac.md).

**Testing:** macOS does not open an ad hoc build with a double-click the first time.

1. Download `CrownOS-Installer.pkg` from the newest `app-<number>` release and open it. It installs the app and its helper.
2. If macOS blocks it, choose **System Settings → Privacy & Security → Open Anyway**.

## For maintainers

- Identity, hosting and the catalog location: `macOS/Packaging/identity.conf` (the catalog is `INSTALLER_PUBLIC_BASE/INSTALLER_STREAM_PATH/catalog.signed.json`). After changing it, regenerate `macOS/Release/release.json` with `macOS/scripts/make-release-descriptor --adhoc`.
- Catalog trust root: `keys/crownos-catalog.ed25519.pub` (raw 32 bytes), copied to `macOS/Release/trust-root.ed25519.pub`, with its SHA-256 in `INSTALLER_TRUST_ROOT_FINGERPRINT`. The key committed now is a placeholder; replace it with the real catalog key.
- The one distribution is `macOS/Sources/AuroraAppleInstaller/Distributions/CrownOS.swift`, profile `crownos-desktop`, layout `alarm-btrfs-v1`.
- CI: `.github/workflows/build-app.yml` makes the testing builds and `.github/workflows/release-app.yml` the signed release. [Signed releases](macOS/docs/release.md) lists the secrets, the artifacts and the file names. Upstream's workflows, which need Aurora's infrastructure and Apple secrets, are parked in `.github/upstream-workflows-disabled/`.

---

# Aurora Installer

A native macOS app for installing Aurora Linux on Apple Silicon Macs.

Choose **Aurora Fedora Remix** (defaulting to **GNOME**), **Aurora ALARM** or **Aurora NixOS**, with **KDE Plasma**, **GNOME** or a **minimal shell** system.

The app and privileged helper use a built-in Swift engine for disk planning, partitioning, image writing, firmware extraction and Recovery setup. Installation runs without a Python runtime or a downloaded engine.

## Downloads

See [Aurora distributions](https://github.com/aurora-silicon/aurora-distributions) for current downloads, supported Macs and hardware validation. Follow the app's installation and Recovery instructions.

## Development

The app requires macOS 15+, Swift 6.2+ and XcodeBuildMCP. Build a simulation preview:

```sh
cd macOS
XCODEBUILDMCP=/path/to/xcodebuildmcp bash Packaging/build-aurora-preview.sh /absolute/output
open "/absolute/output/Aurora Installer.app" --args --simulate
```

The preview uses simulated data and does not change disks or register a helper. See [macOS development](macOS/README.md) for tests, packaging and the source layout.

An installed system boots with one picture on screen from power-on to the desktop; [flicker-free boot](https://github.com/aurora-silicon/aurora-distributions/blob/main/docs/flicker-free-boot.md) describes each boot stage, the branding a distribution or downstream configures, and how to verify it.

Existing Linux installations get speaker tuning from `aurora-speaker-upgrade` (speakerguardd), which takes it from the pinned macOS restore image, and keep their Wi-Fi and Bluetooth firmware on their stub firmware's restore image with [aurora-wifi-firmware](tools/wifi-firmware/README.md).

## Credits

Aurora Installer builds on work from the Asahi Linux contributors and the Omarchy macOS installer. Attribution and import history are retained in [provenance](macOS/docs/extraction.md) and the [firmware library notes](macOS/Sources/AuroraFirmware/PROVENANCE.md).

Licensed under [MIT](LICENSE); third-party notices remain with their sources.

## Release channels

A new installation opens on Edge when the selected distribution profile's signed, qualified Edge catalog (built from both Linux and Mesa `aurora-edge` sources) admits the Mac and lists it as family-qualified (its chip family passed the Edge rows on a named machine), and on Testing, shown as Nightly, otherwise. An Edge catalog that cannot be fetched or verified never falls back to Testing, Reset and Update Boot Loader keep the channel an installation came from, and a choice in the Release channel menu always wins.

New Edge catalogs use a separate endpoint from the legacy development URL. Signed channel identity, packaged source revisions/trees and detached qualification evidence separate Edge from Testing. Existing development rollback state is retained for Testing; Edge uses its own rollback floor. No existing Testing set is promoted to Edge by these changes.
