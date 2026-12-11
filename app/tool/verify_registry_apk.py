"""Verify the production registry and fixture exclusion in a release APK."""

import hashlib
import json
import sys
from pathlib import Path
from zipfile import ZipFile


def verify(apk: Path) -> None:
    root = Path(__file__).resolve().parents[2]
    asset = "assets/engine/gr_trusted_domains.v1.json"
    manifest = json.loads(
        (root / "packages/sigoura_engine/data/DATASETS_MANIFEST.json").read_text(
            encoding="utf-8"
        )
    )
    record = next(
        entry for entry in manifest["datasets"]
        if entry["datasetId"] == "sigoura_gr_trusted_domains_v1"
    )
    markers = (b"0.1.0-synthetic-dev", b"GR-SYNTH", b"synthetic-fixture.invalid")
    with ZipFile(apk) as archive:
        names = archive.namelist()
        data = archive.read("assets/flutter_assets/" + asset)
        if hashlib.sha256(data).hexdigest() != record["sha256"]:
            raise SystemExit("Packaged registry SHA-256 differs from the manifest")
        if json.loads(data)["registryVersion"] != record["version"]:
            raise SystemExit("Packaged registry version differs from the manifest")
        libraries = [
            name for name in names
            if name.startswith("lib/") and name.endswith("/libapp.so")
        ]
        if not libraries:
            raise SystemExit("No compiled Dart AOT libraries found")
        for name in names:
            if name.startswith("assets/flutter_assets/") or name in libraries:
                contents = archive.read(name)
                if "synthetic" in name.lower() or any(
                    marker in contents for marker in markers
                ):
                    raise SystemExit(f"Synthetic fixture found in release package: {name}")
    print(f"Verified registry {record['version']} ({record['sha256']}) and {len(libraries)} AOT libraries")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
