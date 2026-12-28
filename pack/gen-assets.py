#!/usr/bin/env python3
"""Generate GRUB theme PNG assets (background, selection pixmaps, class icons) with stdlib only."""
import json
import os
import struct
import sys
import zlib

FONT = {
    "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
    "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
    "C": ["01111", "10000", "10000", "10000", "10000", "10000", "01111"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "F": ["11111", "10000", "10000", "11110", "10000", "10000", "10000"],
    "G": ["01111", "10000", "10000", "10111", "10001", "10001", "01111"],
    "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
    "I": ["11111", "00100", "00100", "00100", "00100", "00100", "11111"],
    "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
    "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
    "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
    "V": ["10001", "10001", "10001", "10001", "10001", "01010", "00100"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
    "Z": ["11111", "00001", "00010", "00100", "01000", "10000", "11111"],
    "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
    "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    " ": ["00000"] * 7,
}

CLASS_COLORS = {
    "ubuntu": (233, 84, 32), "mint": (87, 198, 110), "kali": (65, 95, 186),
    "debian": (207, 42, 73), "arch": (23, 147, 209), "fedora": (60, 100, 210),
    "rhel": (204, 24, 30), "suse": (126, 196, 43), "alpine": (19, 110, 154),
    "windows": (20, 130, 215), "vmware": (90, 120, 220), "proxmox": (210, 130, 40),
    "truenas": (0, 145, 120), "rescue": (220, 160, 40), "clonezilla": (30, 130, 60),
    "tails": (100, 90, 160), "linux": (120, 140, 165), "utility": (110, 155, 175),
    "power": (200, 70, 70), "back": (110, 120, 140),
}


def png(path, w, h, pixels):
    """pixels: list of RGBA tuples, row-major."""
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            r, g, b, a = pixels[y * w + x]
            raw.extend((r & 255, g & 255, b & 255, a & 255))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    out = b"\x89PNG\r\n\x1a\n"
    out += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    out += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    out += chunk(b"IEND", b"")
    with open(path, "wb") as fh:
        fh.write(out)


def blank(w, h, color=(0, 0, 0, 0)):
    return [color] * (w * h)


def rect(px, w, h, x0, y0, x1, y1, color):
    x0, y0 = max(0, x0), max(0, y0)
    x1, y1 = min(w, x1), min(h, y1)
    for y in range(y0, y1):
        for x in range(x0, x1):
            px[y * w + x] = color


def text(px, w, h, x0, y0, s, color, scale=3):
    cx = x0
    for ch in s.upper():
        glyph = FONT.get(ch, FONT[" "])
        for gy, row in enumerate(glyph):
            for gx, bit in enumerate(row):
                if bit == "1":
                    rect(px, w, h, cx + gx * scale, y0 + gy * scale,
                         cx + (gx + 1) * scale, y0 + (gy + 1) * scale, color)
        cx += 6 * scale


def background(path):
    w, h = 1024, 768
    px = blank(w, h)
    for y in range(h):
        t = y / h
        c = (int(11 + 8 * t), int(13 + 10 * t), int(18 + 14 * t), 255)
        for x in range(w):
            px[y * w + x] = c
    grid = (24, 30, 40, 255)
    for x in range(0, w, 32):
        rect(px, w, h, x, 0, x + 1, h, grid)
    for y in range(0, h, 32):
        rect(px, w, h, 0, y, w, y + 1, grid)
    rect(px, w, h, 60, 56, 964, 58, (126, 224, 210, 255))
    text(px, w, h, 62, 76, "NOCTIS", (126, 224, 210, 255), scale=8)
    text(px, w, h, 62, 156, "VENTOY BOOT SELECTION", (150, 166, 188, 255), scale=3)
    rect(px, w, h, 60, h - 78, 964, h - 77, (40, 52, 68, 255))
    png(path, w, h, px)


def selection(path, part):
    w = h = 32
    px = blank(w, h)
    accent = (126, 224, 210, 255)
    fill = (22, 32, 46, 220)
    if part == "c":
        rect(px, w, h, 0, 0, w, h, fill)
    elif part in ("n", "s", "e", "w"):
        if part == "n":
            rect(px, w, h, 0, 0, w, 3, accent)
        elif part == "s":
            rect(px, w, h, 0, h - 3, w, h, accent)
        elif part == "e":
            rect(px, w, h, w - 3, 0, w, h, accent)
        else:
            rect(px, w, h, 0, 0, 3, h, accent)
    else:
        x = 0 if "w" in part else w - 3
        y = 0 if "n" in part else h - 3
        rect(px, w, h, x, y, x + 3, y + 3, accent)
    png(path, w, h, px)


def icon(path, name):
    w = h = 32
    px = blank(w, h)
    color = CLASS_COLORS.get(name, (120, 140, 165))
    rect(px, w, h, 1, 1, w - 1, h - 1, (color[0], color[1], color[2], 60))
    rect(px, w, h, 0, 0, w, 2, (color[0], color[1], color[2], 255))
    rect(px, w, h, 0, h - 2, w, h, (color[0], color[1], color[2], 255))
    rect(px, w, h, 0, 0, 2, h, (color[0], color[1], color[2], 255))
    rect(px, w, h, w - 2, 0, w, h, (color[0], color[1], color[2], 255))
    letter = name[0].upper() if name and name[0].upper() in FONT else "L"
    text(px, w, h, 8, 8, letter, (240, 245, 250, 255), scale=2)
    png(path, w, h, px)


def main():
    base = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "ventoy")
    manifest = json.load(open(os.path.join(os.path.dirname(__file__), "manifest.json"), encoding="utf-8"))
    theme = os.path.join(base, "theme", "noctis")
    icons = os.path.join(theme, "icons")
    os.makedirs(icons, exist_ok=True)
    background(os.path.join(theme, "background.png"))
    for part in ("n", "ne", "e", "se", "s", "sw", "w", "nw", "c"):
        selection(os.path.join(theme, f"select_{part}.png"), part)
    for cls in manifest["classes"]:
        icon(os.path.join(icons, f"{cls}.png"), cls)
    # Ventoy also supports /ventoy/icons/<class>.png for non-themed lookups
    root_icons = os.path.join(base, "icons")
    os.makedirs(root_icons, exist_ok=True)
    for cls in manifest["classes"]:
        icon(os.path.join(root_icons, f"{cls}.png"), cls)
    print("generated theme background, 9 selection pixmaps, %d class icons" % len(manifest["classes"]))


if __name__ == "__main__":
    main()
