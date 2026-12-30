#!/usr/bin/env python3
"""Test DistributionCatalog against the real catalog verifier.

usage: distribution-catalog-ffi.py LIBRARY_DIRECTORY SCRATCH_DIRECTORY

LIBRARY_DIRECTORY holds libinstall_ffi.a (crownos-install-common, install-ffi)
for this computer. The signing key exists only in the memory of this script.
Needs swift and the Python package cryptography.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

PACKAGE = Path(__file__).resolve().parents[1] / "DistributionCatalog"


def artifact(name):
    url = f"https://example.invalid/{name}"
    return {"url": url, "mirrors": [], "size": 10, "sha256": hashlib.sha256(name.encode()).hexdigest(), "signature": f"{url}.sig"}


def main():
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 64
    library, scratch = (Path(argument).resolve() for argument in sys.argv[1:])
    fixture = scratch / "fixture"
    fixture.mkdir(parents=True, exist_ok=True)
    entry = {
        "host": "macos", "architecture": "aarch64", "platform": "apple-silicon", "models": ["Mac14,2"],
        "status": "stable", "version": "1.0.0", "minimum_assistant": "0.1.0", "handoff_version": 2,
        "limitations": ["Synthetic test entry"], "guide": "https://example.invalid/guide",
        "assistant": artifact("installer.pkg"), "image": artifact("image.json"), "payload": [],
    }
    catalog = json.dumps({"schema_version": 1, "sequence": 1, "entries": [entry]}).encode()
    key = Ed25519PrivateKey.generate()
    (fixture / "catalog.json").write_bytes(catalog)
    (fixture / "catalog.sig").write_text(key.sign(catalog).hex() + "\n")
    environment = os.environ | {
        "CROWNOS_INSTALL_FFI_DIR": str(library), "CATALOG_FIXTURE_DIR": str(fixture),
        "CROWNOS_CATALOG_PUBLIC_KEY": key.public_key().public_bytes_raw().hex(),
    }
    return subprocess.run(["swift", "test", "--package-path", str(PACKAGE), "--scratch-path", str(scratch / "build"),
                           "--filter", "LinkedCatalogVerifierTests"], env=environment, check=False).returncode


if __name__ == "__main__":
    sys.exit(main())
