#!/usr/bin/env python3
"""Generate update.json and SHA256SUMS directly from a verified, signed APK.

All values (applicationId, versionName, versionCode, minSdk, ABIs, sizeBytes,
sha256, signingCertificateSha256) are read directly from the final APK binary
via apkanalyzer/apksigner/unzip so metadata cannot drift from the artifact.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path


def run(cmd: list[str]) -> str:
    res = subprocess.run(cmd, check=True, capture_output=True, text=True)
    return res.stdout.strip()


def find_build_tool(name: str) -> str:
    android_home = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT") or "/opt/android-sdk"
    bt_dir = Path(android_home) / "build-tools"
    if bt_dir.exists():
        candidates = sorted(bt_dir.iterdir(), key=lambda p: [int(x) for x in re.findall(r"\d+", p.name)])
        for c in reversed(candidates):
            exe = c / name
            if exe.exists() and os.access(exe, os.X_OK):
                return str(exe)
    return name


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def extract_abis(apk_path: Path) -> list[str]:
    abis = set()
    with zipfile.ZipFile(apk_path, "r") as zf:
        for info in zf.infolist():
            if info.filename.startswith("lib/"):
                parts = info.filename.split("/")
                if len(parts) >= 3 and parts[1]:
                    abis.add(parts[1])
    return sorted(abis)


def extract_signer_sha256(apk_path: Path) -> str:
    apksigner = find_build_tool("apksigner")
    out = run([apksigner, "verify", "--verbose", "--print-certs", str(apk_path)])
    m = re.search(r"Signer #1 certificate SHA-256 digest:\s*([0-9a-fA-F]{64})", out)
    if not m:
        raise RuntimeError(f"Could not extract signer SHA-256 from apksigner output:\n{out}")
    return m.group(1).lower()


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate update.json and SHA256SUMS from signed APK")
    parser.add_argument("--apk", required=True, type=Path, help="Path to signed universal APK")
    parser.add_argument("--tag", required=True, help="Immutable release tag (e.g. v2.0.0)")
    parser.add_argument("--repo", default="oneclicksolutiononline-max/bike", help="GitHub owner/repo")
    parser.add_argument("--channel", default="stable", choices=["stable", "beta", "migration"])
    parser.add_argument("--expected-app-id", default="com.mybike.my_bike")
    parser.add_argument("--notes-en", default="GPS ride tracking, Google Maps two-wheeler route comparison, paid ride profit calculator, offline SQLite sync, and verified in-app updates.")
    parser.add_argument("--notes-mr", default="GPS प्रवास ट्रॅकिंग, Google Maps दुचाकी मार्ग तुलना, नफा-खर्च हिशोब, ऑफलाइन SQLite सिंक आणि सुरक्षित इन-अ‍ॅप अपडेट्स.")
    parser.add_argument("--out-dir", required=True, type=Path, help="Output directory for update.json and SHA256SUMS")
    parser.add_argument("--apk-url", default="", help="Override fixed download URL (defaults to tag-specific GitHub release asset)")
    parser.add_argument("--min-android-version-code", type=int, default=0, help="Fail if APK versionCode <= this value")
    args = parser.parse_args()

    apk = args.apk.resolve()
    if not apk.is_file():
        print(f"ERROR: APK not found: {apk}", file=sys.stderr)
        return 1

    app_id = run(["apkanalyzer", "manifest", "application-id", str(apk)])
    version_name = run(["apkanalyzer", "manifest", "version-name", str(apk)])
    version_code = int(run(["apkanalyzer", "manifest", "version-code", str(apk)]))
    min_sdk = int(run(["apkanalyzer", "manifest", "min-sdk", str(apk)]))
    abis = extract_abis(apk)
    size_bytes = apk.stat().st_size
    digest = sha256_file(apk)
    signer_sha256 = extract_signer_sha256(apk)

    if app_id != args.expected_app_id:
        raise RuntimeError(f"applicationId mismatch: got {app_id!r}, expected {args.expected_app_id!r}")
    if version_code <= args.min_android_version_code:
        raise RuntimeError(f"versionCode {version_code} must be > {args.min_android_version_code}")

    apk_url = args.apk_url or f"https://github.com/{args.repo}/releases/download/{args.tag}/{apk.name}"
    if "/releases/latest/" in apk_url:
        raise RuntimeError("apkUrl must be fixed to a specific release tag, never /releases/latest/")

    manifest = {
        "schemaVersion": 1,
        "channel": args.channel,
        "applicationId": app_id,
        "versionName": version_name,
        "versionCode": version_code,
        "minSdk": min_sdk,
        "supportedAbis": abis,
        "tag": args.tag,
        "publishedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "apkFileName": apk.name,
        "apkUrl": apk_url,
        "sizeBytes": size_bytes,
        "sha256": digest,
        "signingCertificateSha256": signer_sha256,
        "notes": {
            "en": args.notes_en,
            "mr": args.notes_mr,
        },
    }

    args.out_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = args.out_dir / "update.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    sums_path = args.out_dir / "SHA256SUMS"
    sums_path.write_text(f"{digest}  {apk.name}\n", encoding="utf-8")

    print(f"Wrote {manifest_path} and {sums_path}")
    print(json.dumps(manifest, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
