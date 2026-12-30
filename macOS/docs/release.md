# Signed releases

`.github/workflows/release-app.yml` builds, signs and notarizes the two installer packages. A tag `v<version>` also publishes them as a GitHub release. A manual run makes only the artifacts. `.github/workflows/build-app.yml` continues to make the ad hoc testing builds from `main`.

## Setup

Make a GitHub Actions environment with the name `apple-signing` and required reviewers. Put these secrets in it:

| Secret | Value |
| --- | --- |
| `APPLE_TEAM_ID` | The ten characters of the Apple Developer team |
| `APPLE_CERTIFICATE_P12_BASE64`, `APPLE_CERTIFICATE_PASSWORD` | The Developer ID Application certificate with its key |
| `APPLE_SIGNING_IDENTITY` | The SHA-1 fingerprint of that certificate, 40 hex digits |
| `APPLE_INSTALLER_CERTIFICATE_P12_BASE64`, `APPLE_INSTALLER_CERTIFICATE_PASSWORD` | The Developer ID Installer certificate with its key |
| `APPLE_INSTALLER_SIGNING_IDENTITY` | The SHA-1 fingerprint of that certificate, 40 hex digits |
| `APPLE_NOTARY_KEY_BASE64`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID` | The App Store Connect API key for `notarytool` |
| `CROWNOS_SOURCES_TOKEN` | Optional. A token that can read the CrownOS source repositories while they are private. Make this one a repository secret, because the launcher job has no environment |

Set these variables for the repository, not for the environment. They are not secret:

| Variable | Value |
| --- | --- |
| `CROWNOS_CATALOG_PUBLIC_KEY` | The Ed25519 public key of `https://download.crownos.org/catalog.json`, 64 lowercase hex digits |
| `CROWNOS_INSTALL_COMMON_REF` | The full commit of `crownos-install-common` that holds `install-ffi` 0.1.0 |
| `CROWNOS_LAUNCHER_SOURCES` | Optional. The commits of the CrownUI launcher. See [the launcher](#the-crownui-launcher) |

`CROWNOS_CATALOG_PUBLIC_KEY` is not the key in `keys/crownos-catalog.ed25519.pub`. The first key signs the list of all CrownOS downloads. The second key signs the Aurora-derived catalog of the Apple silicon image. The Apple silicon app checks both.

A run stops if a secret or a variable is missing. It never makes an ad hoc package instead.

## Artifacts

| Workflow | Artifact name | Files |
| --- | --- | --- |
| `release-app.yml` | `crownos-mac-installers` | `CrownOS-Installer-<version>-apple-silicon.pkg`, `CrownOS-Installer-<version>-mac-intel.pkg`, `build.json`, `SHA256SUMS` |
| `release-app.yml` | `crownos-mac-installers-evidence` | `packaging.log`, `toolchain.txt` |
| `build-app.yml` | `crownos-installer` | Ad hoc testing builds. Do not put them in a distribution release |
| `build-app.yml` | `crownos-installer-mac-intel-testing` | `CrownOS-Installer-mac-intel-testing.zip`, ad hoc, without the catalog verifier |
| `crownos-mac`: `release.yml` | `crownos-apple-silicon-image` | `crownos-apple-silicon-<version>.json`, `release-lock.json`, `first-boot-packages.sha256`, `SHA256SUMS` |

GitHub gives each artifact a numeric ID when the run uploads it. The ID is different for each run, so it cannot be in this document. The run summary shows the run ID, the artifact ID and the SHA-256 of the artifact archive. `release-app.yml` also gives the ID as the job output `artifact-id`. To get one from a fixed run:

```sh
gh api "repos/Crown-OS/crownos-mac-installer/actions/runs/$RUN_ID/artifacts" --jq '.artifacts[] | select(.name == "crownos-mac-installers") | {id, digest, head_sha: .workflow_run.head_sha}'
gh run download "$RUN_ID" --repo Crown-OS/crownos-mac-installer --name crownos-mac-installers --dir mac-installers
(cd mac-installers && sha256sum --check --strict SHA256SUMS)
```

An artifact stays for 30 days. `build.json` has the keys `version`, `commit`, `run_id`, `install_common_commit`, `install_ffi_version`, `catalog_public_key` and `launcher_sources` (`null` without the launcher). The artifact `crownos-launcher-unsigned` is only for the same run. Before you use a run, check that `commit` is the expected commit and that `catalog_public_key` is the key of the catalog that you sign.

In the distribution catalog:

| Entry | `assistant` | `image` |
| --- | --- | --- |
| `apple-silicon`, `aarch64`, `macos` | `CrownOS-Installer-<version>-apple-silicon.pkg` | `crownos-apple-silicon-<version>.json` from `crownos-mac` |
| `mac-intel`, `x86_64`, `macos` | `CrownOS-Installer-<version>-mac-intel.pkg` | The `.iso` of the `mac-intel` platform |

`payload` is empty for both. `minimum_assistant` must not be above 0.1.0, because `install-ffi` 0.1.0 compares it with its own version. The apps then compare it with their app version. A stable entry must name exact models from `sysctl -n hw.model`, for example `Mac14,2`.

## One bundle identifier

Both packages install the Swift app as `/Applications/CrownOS Installer.app` with the bundle identifier `org.crownos.installer`, and the main executable of that bundle is the Swift app. `open -b org.crownos.installer` thus always starts Swift, on Apple silicon and on Intel. The launcher has the identifier `org.crownos.MigrationAssistant`. It must not use the identifier of the Swift app: macOS could then open the launcher instead.

On an Intel Mac, a front end can also run the steps through `Contents/MacOS/IntelMacInstaller --engine`. See [the Intel guide](intel-mac.md#engine-mode).

## The CrownUI launcher

With the variable `CROWNOS_LAUNCHER_SOURCES`, both packages also install `/Applications/CrownOS Migration Assistant.app`. This is `migration-assistant` with the native CrownUI window. The person sees these steps:

1. The package installs both apps. On Apple silicon it then opens the launcher. On an Intel Mac the person opens it from Applications.
2. The launcher checks the signed catalog for this Mac and shows the release and its limitations.
3. **Continue** opens the Swift app with `open -b org.crownos.installer`. The Swift app checks the catalog and the Mac again. It does not use a result of the launcher.

The launcher is a separate component of the package, `org.crownos.installer.pkg.launcher`. The Swift app, its helper and its Recovery app do not change, and the launcher has no privileges. A person can always open CrownOS Installer directly, also for repair or removal, or if the launcher does not start.

The value is one JSON object with a full commit for each repository. A `sources.json` of the distribution workflow for a PC platform has these commits in `sources`:

```json
{"migration-assistant": "<commit>", "crownos-install-common": "<commit>", "crownui": "<commit>", "crownos-config": "<commit>", "crownos-ipc": "<commit>", "crownos-protocols": "<commit>", "crownos-voice": "<commit>"}
```

The commit of `crownos-install-common` must be the same as `CROWNOS_INSTALL_COMMON_REF`. The job `launcher` builds both architectures without a secret. The job `packages` then checks the architecture, the catalog key and the loaded libraries, and signs `libimpeller.dylib` and the app with the certificate of the Swift app. If the launcher is on and its build fails, there is no package.

Without the variable the packages have only the Swift app. Keep it empty until the launcher passed a test on one Mac of each architecture.

## What the packages check

- The Apple silicon app opens on Stable. It gets the entry for its model from the signed distribution catalog, checks the size and the SHA-256 of the image catalog, and then does all checks of the other channels with its own trust root.
- The app keeps the highest catalog sequence that it accepted and refuses an older catalog.
- An ad hoc build has no verifier. Its Stable channel stays as before, and it opens on Testing.

## Checks without a Mac

`macOS/test/all` runs the script tests with synthetic tools. The packages `DistributionCatalog` and `IntelMac` also build and test with Swift on Linux:

```sh
swift test --package-path macOS/DistributionCatalog
swift test --package-path macOS/IntelMac
python3 macOS/test/distribution-catalog-ffi.py LIBRARY_DIRECTORY SCRATCH_DIRECTORY
```

These checks do not replace a signed build, or an installation on each Mac model that the catalog lists.
