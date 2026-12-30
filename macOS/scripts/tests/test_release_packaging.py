"""Checks the release packaging with synthetic Apple tools. Only a Mac with the
real certificates can qualify a signature or a notarization."""
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
TEAM = "TESTTEAM01"
KEY = "ab" * 32


class ReleasePackagingTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.tools = self.root / "tools"
        self.tools.mkdir()
        self.calls = self.root / "calls"
        self.calls.write_text("")

    def tool(self, name, body):
        path = self.tools / name
        path.write_text(f'#!/bin/bash\nprintf "%s\\n" "{name} $*" >> "$CALLS"\n{body}\n')
        path.chmod(0o755)

    def run_script(self, script, *arguments, **environment):
        return subprocess.run(
            ["bash", ROOT / script, *arguments], capture_output=True, text=True, check=False,
            env=os.environ | {"PATH": f"{self.tools}{os.pathsep}{os.environ['PATH']}", "CALLS": str(self.calls),
                              "RUNNER_TEMP": str(self.root)} | environment)

    def test_a_production_descriptor_opens_on_stable_and_pins_the_team(self):
        output = self.root / "release"
        result = self.run_script("Packaging/crownos/prepare-release.sh", "--production", output, AURORA_TEAM_ID=TEAM)
        self.assertEqual(result.returncode, 0, result.stderr)
        for directory in (output, output / "Profiles/crownos-desktop"):
            descriptor = json.loads((directory / "release.json").read_text())
            self.assertEqual(descriptor["default_channel"], "stable")
            self.assertIn("anchor apple generic", descriptor["helper_code_signing_requirement"])
            self.assertIn(f'"{TEAM}"', descriptor["helper_code_signing_requirement"])

    def test_a_testing_descriptor_does_not_change(self):
        output = self.root / "release"
        self.assertEqual(self.run_script("Packaging/crownos/prepare-release.sh", output).returncode, 0)
        self.assertEqual((output / "release.json").read_bytes(), (ROOT / "Release/release.json").read_bytes())
        refused = self.run_script("Packaging/crownos/prepare-release.sh", "--production", self.root / "x", AURORA_TEAM_ID="")
        self.assertNotEqual(refused.returncode, 0)
        self.assertFalse((self.root / "x").exists())

    def notarize(self, *, team=TEAM, timestamp="Signed with a trusted timestamp", status="Accepted"):
        self.calls.write_text("")
        self.tool("pkgutil", f'echo "1. Developer ID Installer: Test ({team})"; echo "{timestamp}"')
        self.tool("xcrun", f'[[ $1 != notarytool ]] || echo \'{{"status":"{status}"}}\'')
        self.tool("spctl", "")
        package = self.root / "test.pkg"
        package.write_text("synthetic")
        return self.run_script("Packaging/notarize-pkg.sh", package, AURORA_NOTARY_PROFILE="p",
                               AURORA_NOTARY_KEYCHAIN="k", AURORA_TEAM_ID=TEAM).returncode

    def test_staples_only_a_package_that_apple_accepted(self):
        self.assertEqual(self.notarize(), 0)
        calls = self.calls.read_text()
        self.assertLess(calls.index("notarytool submit"), calls.index("stapler staple"))
        self.assertIn("spctl --assess --type install", calls)
        self.assertNotEqual(self.notarize(status="Invalid"), 0)
        self.assertNotIn("stapler", self.calls.read_text())

    def test_submits_only_a_package_of_the_release_team(self):
        for change in ({"team": "OTHERTEAM1"}, {"timestamp": ""}):
            with self.subTest(change=change):
                self.assertNotEqual(self.notarize(**change), 0)
                self.assertNotIn("notarytool", self.calls.read_text())

    def signing(self, installer_name=f"Developer ID Installer: Test ({TEAM})"):
        application, installer = "a" * 40, "b" * 40
        self.tool("uname", "echo Darwin")
        self.tool("security", f'''case $1 in
  list-keychains) [[ $* == *" -s "* ]] || echo '    "/synthetic/login.keychain-db"' ;;
  create-keychain) touch "${{@: -1}}" ;;
  delete-keychain) rm "$2" ;;
  find-identity) echo '  1) {application.upper()} "Developer ID Application: Test ({TEAM})"'
    echo '  2) {installer.upper()} "{installer_name}"' ;;
esac''')
        probe = self.root / "probe"
        probe.write_text('env > "$RUNNER_TEMP/environment"\n')
        encoded = base64.b64encode(b"synthetic").decode()
        result = self.run_script(
            "Packaging/with-apple-signing.sh", "bash", probe, GITHUB_ACTIONS="true", APPLE_TEAM_ID=TEAM,
            APPLE_CERTIFICATE_P12_BASE64=encoded, APPLE_CERTIFICATE_PASSWORD="x", APPLE_SIGNING_IDENTITY=application,
            APPLE_INSTALLER_CERTIFICATE_P12_BASE64=encoded, APPLE_INSTALLER_CERTIFICATE_PASSWORD="y",
            APPLE_INSTALLER_SIGNING_IDENTITY=installer)
        self.assertEqual(list(self.root.glob("aurora-signing.*")), [])
        return result

    def test_gives_the_installer_identity_but_no_certificate_to_the_build(self):
        result = self.signing()
        self.assertEqual(result.returncode, 0, result.stderr)
        environment = (self.root / "environment").read_text()
        self.assertIn(f"AURORA_PKG_SIGNING_IDENTITY=Developer ID Installer: Test ({TEAM})\n", environment)
        self.assertNotRegex(environment, r"APPLE_(INSTALLER_)?CERTIFICATE")

    def test_refuses_an_installer_certificate_of_another_team(self):
        self.assertNotEqual(self.signing("Developer ID Installer: Test (OTHERTEAM1)").returncode, 0)
        self.assertFalse((self.root / "environment").exists())

    def test_a_release_executable_needs_the_catalog_key(self):
        executable = self.root / "app"
        for content, status in ((f"code\0{KEY}\0code", 0), ("code", 1)):
            executable.write_text(content)
            self.assertEqual(self.run_script("Packaging/code-contains-catalog-key.sh", executable,
                                             CROWNOS_CATALOG_PUBLIC_KEY=KEY).returncode, status)

    def test_the_intel_package_refuses_apple_silicon(self):
        distribution = self.root / "distribution.xml"
        distribution.write_text('<installer-gui-script minSpecVersion="1"><options customize="never"/></installer-gui-script>')
        self.assertEqual(self.run_script("Packaging/pkg/limit-to-intel", distribution, "12.0").returncode, 0)
        root = ET.parse(distribution).getroot()
        self.assertEqual(root.find("installation-check").get("script"), "isIntelMac()")
        self.assertIn("hw.optional.arm64", root.findtext("script"))
        self.assertEqual(root.find("allowed-os-versions/os-version").get("min"), "12.0")
        self.assertNotEqual(self.run_script("Packaging/pkg/limit-to-intel", distribution, "12.0").returncode, 0)

    def launcher(self, *, architecture="arm64", key=KEY, loads="@executable_path/../Frameworks/libimpeller.dylib"):
        self.calls.write_text("")
        build = self.root / "build"
        build.mkdir(exist_ok=True)
        (build / "migration-assistant").write_text(f"code\0{key}\0code")
        (build / "libimpeller.dylib").write_text("library")
        self.tool("lipo", f"echo {architecture}")
        self.tool("otool", f'echo "$2:"; echo "	/usr/lib/libSystem.B.dylib (version 1)"; echo "	{loads} (version 1)"')
        for name in ("plutil", "install_name_tool", "codesign"):
            self.tool(name, "")
        self.tool("pkgbuild", f'[[ $1 != --root ]] || (cd "$2" && find . -type f | sort > "{self.root}/payload")')
        return self.run_script(
            "Packaging/launcher/build-component.sh", build, "arm64", self.root / "launcher.pkg",
            AURORA_APP_SIGNING_IDENTITY="a" * 40, AURORA_APP_VERSION="1.2.3", CROWNOS_CATALOG_PUBLIC_KEY=KEY)

    def test_the_launcher_is_a_separate_signed_app_with_its_library(self):
        result = self.launcher()
        self.assertEqual(result.returncode, 0, result.stderr)
        app = "./Applications/CrownOS Migration Assistant.app/Contents"
        self.assertEqual((self.root / "payload").read_text().splitlines(), [
            f"{app}/Frameworks/libimpeller.dylib", f"{app}/Info.plist", f"{app}/MacOS/migration-assistant",
            f"{app}/Resources/AuroraInstaller.icns"])
        calls = self.calls.read_text()
        self.assertIn("CFBundleIdentifier -string org.crownos.MigrationAssistant ", calls)
        signed = [line for line in calls.splitlines() if line.startswith("codesign --force")]
        self.assertTrue(signed[0].endswith("libimpeller.dylib"), signed)
        self.assertTrue(signed[1].endswith(".app"), signed)
        self.assertLess(calls.index("install_name_tool"), calls.index("codesign --force"))

    def test_refuses_a_launcher_that_a_release_cannot_use(self):
        for change in ({"architecture": "x86_64"}, {"key": "cd" * 32}, {"loads": "./libimpeller.dylib"}):
            with self.subTest(change=change):
                self.assertNotEqual(self.launcher(**change).returncode, 0)
                self.assertNotIn("codesign", self.calls.read_text())

    def test_the_launcher_does_not_share_an_identifier_with_the_swift_app(self):
        identity = dict(re.findall(r'^(INSTALLER_\w+)="([^"]+)"$', (ROOT / "Packaging/identity.conf").read_text(), re.M))
        identifiers = [value for name, value in identity.items() if name.endswith("_IDENTIFIER")]
        self.assertEqual(len(identifiers), len({value.lower() for value in identifiers}))

    def test_both_apps_have_one_identifier_and_start_swift(self):
        intel = (ROOT / "IntelMac/Packaging/build-app.sh").read_text()
        self.assertIn('set_property CFBundleIdentifier "$INSTALLER_APP_IDENTIFIER"', intel)
        for path, executable in (("Packaging/Info.plist", "AuroraInstaller"),
                                 ("IntelMac/Packaging/Info.plist", "IntelMacInstaller")):
            found = re.search(r"<key>CFBundleExecutable</key>\s*<string>([^<]+)</string>", (ROOT / path).read_text())
            self.assertEqual(found.group(1), executable)


if __name__ == "__main__":
    unittest.main()
