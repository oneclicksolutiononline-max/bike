#!/usr/bin/env python3
"""Small updates: what turns an earlier signed APK into the new one, byte for byte.

An APK is a zip file. Most of what is in it does not change from one version to the next and is
taken from the My Bike that is on the phone already; of what did change only the difference is
sent. The phone rebuilds the very file of the release, so its SHA-256 and signature are checked
as if it had been downloaded whole. Every patch is applied here first and thrown away when the
result is not exactly that file.

File: b"MBPATCH1", length of a JSON head (4 bytes, big endian), the head, then three zlib streams:
  ops   varints: kind, length, and for kinds 0 and 1 a position in the old file
        0 = copy from the old file, 1 = old bytes + difference (mod 256), 2 = new bytes
  diff  the differences of every kind 1, one after the other
  raw   the bytes of every kind 2, one after the other
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
import zipfile
import zlib
from pathlib import Path

MAGIC = b"MBPATCH1"
COPY, ADD, RAW = 0, 1, 2
# Shorter equal stretches cost more to describe than to send.
LEAST_COPY = 32


def varint(n: int) -> bytes:
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


class Patch:
    def __init__(self) -> None:
        self.ops: list[list[int]] = []
        self.diff = bytearray()
        self.raw = bytearray()

    def copy(self, at: int, n: int) -> None:
        if n and self.ops and self.ops[-1][0] == COPY and self.ops[-1][2] + self.ops[-1][1] == at:
            self.ops[-1][1] += n
        elif n:
            self.ops.append([COPY, n, at])

    def new(self, data: bytes) -> None:
        if not data:
            return
        self.raw += data
        if self.ops and self.ops[-1][0] == RAW:
            self.ops[-1][1] += len(data)
        else:
            self.ops.append([RAW, len(data)])

    def changed(self, old: bytes, base: int, data: bytes) -> None:
        """[data] as the difference to [old], which starts at [base] in the old file."""
        from bsdiff4 import core

        control, diff, extra = core.diff(old, data)
        at = d = e = 0
        # Three numbers of eight bytes for each step, the smallest byte first; the highest bit is the sign.
        numbers = [-(n & (1 << 63) - 1) if n >> 63 else n for (n,) in struct.iter_unpack("<Q", control)]
        for add, fresh, seek in zip(numbers[0::3], numbers[1::3], numbers[2::3]):
            if add:
                self.ops.append([ADD, add, base + at])
                self.diff += diff[d : d + add]
            d += add
            at += add
            self.new(extra[e : e + fresh])
            e += fresh
            at += seek

    def file(self, head: dict) -> bytes:
        parts = [zlib.compress(b, 9) for b in (b"".join(varint(x) for op in self.ops for x in op), bytes(self.diff), bytes(self.raw))]
        text = json.dumps({**head, "ops": len(parts[0]), "diff": len(parts[1]), "raw": len(parts[2])}, separators=(",", ":")).encode()
        return MAGIC + struct.pack(">I", len(text)) + text + b"".join(parts)


def rebuild(old: bytes, patch: bytes) -> bytes:
    """What the phone does; see PatchFile.kt."""
    if patch[:8] != MAGIC:
        raise ValueError("no patch")
    n = struct.unpack(">I", patch[8:12])[0]
    head, at = json.loads(patch[12 : 12 + n]), 12 + n
    streams = []
    for k in ("ops", "diff", "raw"):
        streams.append(zlib.decompress(patch[at : at + head[k]]))
        at += head[k]
    ops, diff, raw = streams
    out, i, d, r = bytearray(), 0, 0, 0

    def number() -> int:
        nonlocal i
        v = shift = 0
        while True:
            b = ops[i]
            i += 1
            v |= (b & 0x7F) << shift
            shift += 7
            if not b & 0x80:
                return v

    while i < len(ops):
        kind, size = number(), number()
        if kind == RAW:
            out += raw[r : r + size]
            r += size
            continue
        pos = number()
        if kind == COPY:
            out += old[pos : pos + size]
        else:
            # A sum of big numbers instead of a loop over millions of bytes.
            a, b = old[pos : pos + size], diff[d : d + size]
            out += bytes((x + y) & 255 for x, y in zip(a, b)) if any(b) else a
            d += size
    return bytes(out)


def entries(data: bytes, path: Path) -> tuple[list[tuple[str, int, int, int, zipfile.ZipInfo]], int]:
    """(name, start of the entry, start of its data, end of its data, info) and the end of the last one."""
    found = []
    with zipfile.ZipFile(path) as z:
        for info in sorted(z.infolist(), key=lambda x: x.header_offset):
            at = info.header_offset
            name_len, extra_len = struct.unpack("<HH", data[at + 26 : at + 30])
            start = at + 30 + name_len + extra_len
            found.append((info.filename, at, start, start + info.compress_size, info))
    return found, max((e[3] for e in found), default=0)


def make(old_path: Path, new_path: Path) -> bytes:
    old, new = old_path.read_bytes(), new_path.read_bytes()
    before, old_end = entries(old, old_path)
    after, new_end = entries(new, new_path)
    known = {name: (start, end, info) for name, _, start, end, info in before}
    same_data = {(info.CRC, info.file_size, end - start): start for _, _, start, end, info in before}
    p, at = Patch(), 0
    for name, _, start, end, info in after:
        # The head of the entry, and the filling in front of it.
        p.new(new[at:start])
        data = new[start:end]
        twin = same_data.get((info.CRC, info.file_size, len(data)))
        if twin is not None and len(data) >= LEAST_COPY and old[twin : twin + len(data)] == data:
            p.copy(twin, len(data))
        elif name in known and info.compress_type == known[name][2].compress_type == zipfile.ZIP_STORED and len(data) > 1024:
            a, b, _ = known[name]
            p.changed(old[a:b], a, data)
        else:
            p.new(data)
        at = end
    # The list of contents and the signature.
    p.changed(old[old_end:], old_end, new[at:]) if old_end < len(old) else p.new(new[at:])
    sha = lambda b: hashlib.sha256(b).hexdigest()
    patch = p.file({"base": sha(old), "base_size": len(old), "target": sha(new), "size": len(new)})
    if rebuild(old, patch) != new:
        raise RuntimeError(f"The patch from {old_path.name} does not give {new_path.name}")
    return patch


def main() -> int:
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--dist", required=True, type=Path, help="Folder with update.json and the new APKs; patches are written there")
    a.add_argument("--previous", required=True, type=Path, help="Folder with one folder for each earlier release, named by its tag")
    a.add_argument("--repo", default="oneclicksolutiononline-max/bike")
    args = a.parse_args()
    manifest_path = args.dist / "update.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    tag, made = manifest["tag"], 0
    for file in [manifest, *manifest["variants"]]:
        new, kind = args.dist / file["apkFileName"], file.get("abi", "all")
        file["patches"] = []
        for folder in sorted(args.previous.iterdir(), reverse=True):
            old = folder / file["apkFileName"].replace(tag, folder.name)
            if folder.name == tag or not old.is_file():
                continue
            patch = make(old, new)
            # Then the whole file is hardly more and has less that can go wrong.
            if len(patch) > new.stat().st_size * 0.6:
                print(f"{old.name}: {len(patch) / 1e6:.1f} MB, not worth it")
                continue
            name = f"MyBike-{folder.name}-to-{tag}-{'arm64' if kind == 'arm64-v8a' else kind}.patch"
            (args.dist / name).write_bytes(patch)
            file["patches"].append({
                "baseSha256": hashlib.sha256(old.read_bytes()).hexdigest(),
                "url": f"https://github.com/{args.repo}/releases/download/{tag}/{name}",
                "sizeBytes": len(patch),
                "sha256": hashlib.sha256(patch).hexdigest(),
            })
            made += 1
            print(f"{name}: {len(patch) / 1e6:.1f} MB instead of {new.stat().st_size / 1e6:.1f} MB")
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"{made} patches")
    return 0


if __name__ == "__main__":
    sys.exit(main())
