#!/usr/bin/env python3
"""Inspect a raw Ventoy disk image without root or loop devices."""
import argparse
import json
import os
import struct
import sys

VENTOY_MARKER = b"XXXXXXXXXXXXXXXXVT"
GPT_MAGIC = b"EFI PART"
MBR_TYPES = {0x0B: "fat32", 0x0C: "fat32-lba", 0x07: "ntfs-exfat", 0xEE: "gpt-protective", 0x83: "linux"}


def fs_probe(fh, start_lba, sector_size=512):
    fh.seek(start_lba * sector_size)
    s = fh.read(4096)
    if len(s) < 512:
        return "unknown"
    if s[82:90] == b"FAT32   ":
        return "fat32"
    if s[3:11] == b"EXFAT   ":
        return "exfat"
    if s[54:62] == b"FAT16   ":
        return "fat16"
    if len(s) >= 1084 and struct.unpack_from("<H", s, 1080)[0] == 0xEF53:
        return "ext4"
    return "unknown"


def probe(path):
    out = {"file": path, "size_bytes": os.path.getsize(path), "style": "unknown",
           "mbr_valid": False, "mbr_partitions": [], "gpt": False,
           "gpt_partitions": [], "ventoy_marker": None, "boot_signature": False}
    with open(path, "rb") as fh:
        mbr = fh.read(512)
        out["mbr_valid"] = len(mbr) == 512 and mbr[510:512] == b"\x55\xaa"
        out["boot_signature"] = out["mbr_valid"]
        for i in range(4):
            e = mbr[446 + i * 16:462 + i * 16]
            ptype, start, count = e[4], struct.unpack_from("<I", e, 8)[0], struct.unpack_from("<I", e, 12)[0]
            if ptype == 0 and count == 0:
                continue
            out["mbr_partitions"].append({
                "index": i + 1, "type": ptype, "type_name": MBR_TYPES.get(ptype, "0x%02x" % ptype),
                "start_lba": start, "sectors": count, "fs": fs_probe(fh, start),
            })
        fh.seek(512)
        hdr = fh.read(92)
        if hdr[:8] == GPT_MAGIC:
            out["gpt"] = True
            out["style"] = "gpt"
            entries_lba = struct.unpack_from("<Q", hdr, 72)[0]
            entry_size = struct.unpack_from("<I", hdr, 80)[0]
            count = struct.unpack_from("<I", hdr, 84)[0]
            fh.seek(entries_lba * 512)
            table = fh.read(count * entry_size)
            for i in range(count):
                e = table[i * entry_size:(i + 1) * entry_size]
                if len(e) < 56 or e[:16] == b"\x00" * 16:
                    continue
                start, end = struct.unpack_from("<QQ", e, 32)
                name = e[56:128].decode("utf-16-le", "replace").split("\x00", 1)[0]
                out["gpt_partitions"].append({
                    "index": i + 1, "type_guid": e[:16].hex(),
                    "start_lba": start, "end_lba": end, "name": name,
                    "fs": fs_probe(fh, start) if start else "unknown",
                })
        elif out["mbr_valid"]:
            out["style"] = "mbr"
        # Search first 8 MiB for Ventoy's boot-code marker
        fh.seek(0)
        blob = fh.read(min(8 * 1024 * 1024, out["size_bytes"]))
        pos = blob.find(VENTOY_MARKER)
        if pos >= 0:
            out["ventoy_marker"] = pos
            out["ventoy_installed"] = True
        else:
            out["ventoy_installed"] = False
    return out


def main():
    ap = argparse.ArgumentParser(prog="probe_image")
    ap.add_argument("image")
    ap.add_argument("--compact", action="store_true")
    args = ap.parse_args()
    try:
        r = probe(args.image)
    except OSError as exc:
        print("error:", exc, file=sys.stderr)
        return 1
    print(json.dumps(r, ensure_ascii=False, separators=(",", ":") if args.compact else None,
                     indent=None if args.compact else 2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
