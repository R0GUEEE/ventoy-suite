#!/usr/bin/env python3
"""Create a synthetic MBR/GPT Ventoy-like raw disk image for harness tests and mock mode."""
import argparse
import struct
import sys

VENTOY_MARKER = b"XXXXXXXXXXXXXXXXVT"
SECTOR = 512


def mbr_boot_code():
    code = bytearray(512)
    code[0:3] = b"\xeb\x63\x90"
    code[384:384 + len(VENTOY_MARKER)] = VENTOY_MARKER
    return code


def fat32_boot_sector():
    s = bytearray(512)
    s[0:3] = b"\xeb\x58\x90"
    s[3:11] = b"mkfs.fat"
    s[82:90] = b"FAT32   "
    s[510:512] = b"\x55\xaa"
    return s


def exfat_boot_sector():
    s = bytearray(512)
    s[0:3] = b"\xeb\x76\x90"
    s[3:11] = b"EXFAT   "
    s[510:512] = b"\x55\xaa"
    return s


def write_at(fh, offset, data):
    fh.seek(offset)
    fh.write(data)


def build(path, size_mb, style="mbr", secure=False):
    size = size_mb * 1024 * 1024
    data_start = 2048
    efi_start = 4096
    efi_sectors = 65536  # 32 MiB
    data_sectors = max(1, (size // SECTOR) - data_start - efi_sectors - 128)

    with open(path, "wb") as fh:
        fh.truncate(size)
        boot = mbr_boot_code()
        if style == "gpt":
            e = bytearray(16)
            e[4] = 0xEE
            struct.pack_into("<II", e, 8, 1, min(0xFFFFFFFF, size // SECTOR - 1))
            boot[446:462] = e
        else:
            p1 = bytearray(16)
            p1[4] = 0x0C
            struct.pack_into("<II", p1, 8, data_start, data_sectors)
            p2 = bytearray(16)
            p2[4] = 0x07
            p2[0] = 0x80
            struct.pack_into("<II", p2, 8, efi_start, efi_sectors)
            boot[446:462] = p1
            boot[462:478] = p2
        boot[510:512] = b"\x55\xaa"
        write_at(fh, 0, bytes(boot))

        if style == "gpt":
            hdr = bytearray(92)
            hdr[0:8] = b"EFI PART"
            struct.pack_into("<I", hdr, 8, 0x00010000)
            struct.pack_into("<I", hdr, 12, 92)
            struct.pack_into("<Q", hdr, 24, 1)
            struct.pack_into("<Q", hdr, 32, (size // SECTOR) - 1)
            struct.pack_into("<Q", hdr, 40, 34)
            struct.pack_into("<Q", hdr, 48, (size // SECTOR) - 34)
            struct.pack_into("<Q", hdr, 72, 2)
            struct.pack_into("<I", hdr, 80, 128)
            struct.pack_into("<I", hdr, 84, 128)
            write_at(fh, SECTOR, bytes(hdr))
            entries = bytearray(128 * 128)
            for idx, (start, count, name, guid) in enumerate([
                (efi_start, efi_sectors, "VTOYEFI", bytes.fromhex("c12a7328f81f11d2ba4b00a0c93ec93b")),
                (data_start, data_sectors, "Ventoy", bytes.fromhex("0fc63daf848347728e793d69d8477de4")),
            ]):
                e = entries[idx * 128:(idx + 1) * 128]
                e[0:16] = guid
                struct.pack_into("<QQ", e, 32, start, start + count - 1)
                e[56:56 + len(name) * 2] = name.encode("utf-16-le")
                entries[idx * 128:(idx + 1) * 128] = e
            write_at(fh, 2 * SECTOR, bytes(entries))
            write_at(fh, efi_start * SECTOR, bytes(fat32_boot_sector()))
            write_at(fh, data_start * SECTOR, bytes(exfat_boot_sector()))
        else:
            write_at(fh, data_start * SECTOR, bytes(exfat_boot_sector()))
            write_at(fh, efi_start * SECTOR, bytes(fat32_boot_sector()))

        write_at(fh, 2048 * SECTOR + 384, VENTOY_MARKER)
        if secure:
            write_at(fh, 2048 * SECTOR + 440, b"SECUREBOOT")


def main():
    ap = argparse.ArgumentParser(prog="mkimage")
    ap.add_argument("image")
    ap.add_argument("--size-mb", type=int, default=64)
    ap.add_argument("--style", choices=("mbr", "gpt"), default="mbr")
    ap.add_argument("--secure", action="store_true")
    args = ap.parse_args()
    build(args.image, args.size_mb, args.style, args.secure)
    print("created %s (%d MiB, %s)" % (args.image, args.size_mb, args.style))


if __name__ == "__main__":
    sys.exit(main())
