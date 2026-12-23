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


def _sdk_roots() -> list[Path]:
    roots: list[Path] = []
    for env_key in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        v = os.environ.get(env_key)
        if v:
            roots.append(Path(v))
    for fallback in ("/usr/local/lib/android/sdk", "/opt/android-sdk"):
        p = Path(fallback)
        if p not in roots:
            roots.append(p)
    return roots


def find_build_tool(name: str) -> str:
    for root in _sdk_roots():
        bt_dir = root / "build-tools"
        if bt_dir.exists():
            candidates = sorted(bt_dir.iterdir(), key=lambda p: [int(x) for x in re.findall(r"\d+", p.name)])
            for c in reversed(candidates):
                exe = c / name
                if exe.exists() and os.access(exe, os.X_OK):
                    return str(exe)
    return name


def find_cmdline_tool(name: str) -> str:
    for root in _sdk_roots():
        ct_dir = root / "cmdline-tools"
        if ct_dir.exists():
            for c in [ct_dir / "latest", *sorted(ct_dir.iterdir(), reverse=True)]:
                exe = c / "bin" / name
                if exe.exists() and os.access(exe, os.X_OK):
                    return str(exe)
        legacy = root / "tools" / "bin" / name
        if legacy.exists() and os.access(legacy, os.X_OK):
            return str(legacy)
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


def parse_signer_sha256(out: str) -> str:
    """Read the one signing certificate from `apksigner verify --print-certs`.

    Older versions print "Signer #1 certificate ...", newer ones print one
    "V2 Signer: certificate ..." line per signature scheme.
    """
    found = {
        d.lower()
        for d in re.findall(
            r"^(?:V[\d.]+ )?Signer(?: #\d+)?:? certificate SHA-256 digest:\s*([0-9a-fA-F]{64})\s*$",
            out,
            re.MULTILINE,
        )
    }
    if len(found) != 1:
        raise RuntimeError(f"Expected one signing certificate, found {len(found)} in apksigner output:\n{out}")
    return found.pop()


def extract_signer_sha256(apk_path: Path) -> str:
    apksigner = find_build_tool("apksigner")
    return parse_signer_sha256(run([apksigner, "verify", "--verbose", "--print-certs", str(apk_path)]))


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate update.json and SHA256SUMS from signed APK")
    parser.add_argument("--apk", required=True, type=Path, help="Path to signed universal APK")
    parser.add_argument("--tag", required=True, help="Immutable release tag (e.g. v2.0.0)")
    parser.add_argument("--repo", default="oneclicksolutiononline-max/bike", help="GitHub owner/repo")
    parser.add_argument("--channel", default="stable", choices=["stable", "beta", "migration"])
    parser.add_argument("--expected-app-id", default="com.mybike.my_bike")
    parser.add_argument("--notes-en", default="Profile: a page of your own, with your photo, totals and papers\nSufi: your assistant at the top of every page. She knows your records, remembers what you tell her and prepares entries for you\nApp lock: at once, or after 1, 3, 5 or 30 minutes\nVoice entry is now under the + button\nUpdates are offered when you open the app and load while you use it\nPhotos are kept on the phone and no longer load again each time")
    parser.add_argument("--out-dir", required=True, type=Path, help="Output directory for update.json and SHA256SUMS")
    parser.add_argument("--apk-url", default="", help="Override fixed download URL (defaults to tag-specific GitHub release asset)")
    parser.add_argument("--min-android-version-code", type=int, default=0, help="Fail if APK versionCode <= this value")
    args = parser.parse_args()

    apk = args.apk.resolve()
    if not apk.is_file():
        print(f"ERROR: APK not found: {apk}", file=sys.stderr)
        return 1

    apkanalyzer = find_cmdline_tool("apkanalyzer")
    app_id = run([apkanalyzer, "manifest", "application-id", str(apk)])
    version_name = run([apkanalyzer, "manifest", "version-name", str(apk)])
    version_code = int(run([apkanalyzer, "manifest", "version-code", str(apk)]))
    min_sdk = int(run([apkanalyzer, "manifest", "min-sdk", str(apk)]))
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
