#!/usr/bin/env python3
"""ISO 9660 probe and image classifier for ventoy-suite (no external deps)."""
import argparse
import json
import os
import re
import sys

FAMILIES = [
    ("ubuntu", r"ubuntu|kubuntu|xubuntu|lubuntu|ubuntustudio"),
    ("mint", r"linuxmint|linux-mint|mint"),
    ("kali", r"kali"),
    ("debian", r"debian"),
    ("arch", r"archlinux|arch-|arch_|manjaro|endeavouros|blackarch|archbang"),
    ("fedora", r"fedora"),
    ("rhel", r"rhel|redhat|centos|rocky|almalinux|oraclelinux|ol\d"),
    ("opensuse", r"opensuse|suse|sles"),
    ("alpine", r"alpine"),
    ("void", r"voidlinux|void-live"),
    ("gentoo", r"gentoo|funtoo"),
    ("nixos", r"nixos"),
    ("popos", r"pop-os|pop_os"),
    ("zorin", r"zorin"),
    ("elementary", r"elementaryos|elementary"),
    ("mx", r"mx-?linux|mx_\d"),
    ("tails", r"tails"),
    ("clonezilla", r"clonezilla"),
    ("systemrescue", r"systemrescue|sysresccd|system-rescue"),
    ("partedmagic", r"partedmagic"),
    ("rescue", r"rescue|recovery|gparted|grml|slitaz|puppy|tinycore"),
    ("windows", r"win(dows)?[\s_-]*(1[01]|xp|7|8|server|pe)|winpe|wimboot|en_windows|cn_windows"),
    ("vmware", r"esxi|vmware|vsphere"),
    ("proxmox", r"proxmox|pve"),
    ("truenas", r"truenas|freenas"),
    ("freebsd", r"freebsd"),
    ("openbsd", r"openbsd"),
    ("netbsd", r"netbsd"),
    ("bsd", r"bsd"),
    ("chromeos", r"chromeos|cloudready|fydeos"),
    ("android", r"android|lineageos|blissos"),
    ("macos", r"macos|osx|mac\s?os"),
    ("linux", r"linux|lnx"),
]

ARCHES = [
    ("aarch64", r"aarch64|arm64"),
    ("armhf", r"armhf|armv7"),
    ("x86_64", r"x86_64|amd64|x64"),
    ("i686", r"i386|i686|x86(?!_64)|32bit"),
]

VARIANTS = [
    ("server", r"server"),
    ("desktop", r"desktop"),
    ("netinstall", r"netinstall|netboot|netinst|network|mini"),
    ("live", r"live"),
    ("pe", r"winpe|pe-|_pe"),
    ("rescue", r"rescue|recovery"),
]


def probe_iso(path):
    """Read ISO 9660 PVD (sector 16) and boot record (sector 17)."""
    info = {"volume_id": "", "bootable": False, "iso9660": False, "system_id": ""}
    try:
        with open(path, "rb") as fh:
            fh.seek(32768)
            pvd = fh.read(2048)
            if len(pvd) >= 1024 and pvd[0] == 1 and pvd[1:6] == b"CD001":
                info["iso9660"] = True
                info["volume_id"] = pvd[40:72].decode("ascii", "replace").strip()
                info["system_id"] = pvd[8:40].decode("ascii", "replace").strip()
            fh.seek(34952)
            br = fh.read(2048)
            if len(br) >= 7 and br[0] == 0 and br[1:6] == b"CD001":
                info["bootable"] = b"EL TORITO SPECIFICATION" in br[7:71]
    except OSError:
        pass
    return info


def classify(name, volume_id=""):
    text = f"{name} {volume_id}".lower()
    family = "other"
    for fam, pat in FAMILIES:
        if re.search(pat, text):
            family = fam
            break
    arch = "unknown"
    for a, pat in ARCHES:
        if re.search(pat, text):
            arch = a
            break
    variants = [v for v, pat in VARIANTS if re.search(pat, text)]
    return family, arch, variants


def describe(path, with_hash=False):
    import hashlib
    name = os.path.basename(path)
    iso = probe_iso(path)
    family, arch, variants = classify(name, iso["volume_id"])
    try:
        size = os.path.getsize(path)
    except OSError:
        size = 0
    rec = {
        "path": path,
        "name": name,
        "size": size,
        "family": family,
        "arch": arch,
        "variants": variants,
        "volume_id": iso["volume_id"],
        "system_id": iso["system_id"],
        "iso9660": iso["iso9660"],
        "bootable": iso["bootable"],
    }
    if with_hash:
        h = hashlib.sha256()
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1024 * 1024), b""):
                h.update(chunk)
        rec["sha256"] = h.hexdigest()
    return rec


def main():
    ap = argparse.ArgumentParser(prog="isoprobe")
    ap.add_argument("files", nargs="+")
    ap.add_argument("--hash", action="store_true")
    ap.add_argument("--compact", action="store_true")
    args = ap.parse_args()
    out = [describe(f, args.hash) for f in args.files]
    if args.compact:
        for r in out:
            print(json.dumps(r, ensure_ascii=False))
    else:
        print(json.dumps(out, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
