#!/usr/bin/env python3
"""Validate the Ventoy boot plugin pack."""
import json
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "lib"))
import vjson  # noqa: E402


def png_size(path):
    with open(path, "rb") as fh:
        head = fh.read(24)
    if len(head) < 24 or head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        raise ValueError(f"not a PNG: {path}")
    return struct.unpack(">II", head[16:24])


def check_grub(path, require_ret=True):
    src = open(path, encoding="utf-8").read()
    depth = 0
    in_single = False
    for line_no, raw in enumerate(src.splitlines(), 1):
        line = raw.split("#", 1)[0]
        for ch in line:
            if ch == "'":
                in_single = not in_single
            elif not in_single:
                if ch == "{":
                    depth += 1
                elif ch == "}":
                    depth -= 1
                    if depth < 0:
                        raise ValueError(f"unbalanced '}}' at {path}:{line_no}")
        if in_single:
            raise ValueError(f"unterminated quote at {path}:{line_no}")
    if depth != 0:
        raise ValueError(f"unbalanced '{{' in {path}: depth={depth}")
    if require_ret and "vtoyret" not in src:
        raise ValueError(f"missing vtoyret return item in {path}")


def check_theme(theme_dir, manifest):
    txt = os.path.join(theme_dir, "theme.txt")
    content = open(txt, encoding="utf-8").read()
    for key in ("title:", "desktop-color:", "desktop-image:", "+ boot_menu"):
        if key not in content:
            raise ValueError(f"theme.txt missing {key}")
    m = re.search(r'^\s*desktop-image:\s*"([^"]+)"', content, re.M)
    if not m:
        raise ValueError("desktop-image not quoted in theme.txt")
    bg = os.path.join(theme_dir, m.group(1))
    size = png_size(bg)
    if size == (0, 0):
        raise ValueError("bad background dimensions")
    for part in ("n", "ne", "e", "se", "s", "sw", "w", "nw", "c"):
        png_size(os.path.join(theme_dir, f"select_{part}.png"))
    for cls in manifest["classes"]:
        p = os.path.join(theme_dir, "icons", cls + ".png")
        if png_size(p) != (32, 32):
            raise ValueError(f"bad icon size: {p}")
        png_size(os.path.join(os.path.dirname(theme_dir), "..", "icons", cls + ".png"))


def main():
    pack = os.path.dirname(os.path.abspath(__file__))
    root = os.path.join(pack, "ventoy")
    manifest = json.load(open(os.path.join(pack, "manifest.json"), encoding="utf-8"))
    errors = []

    for target in [os.path.join(root, "ventoy.json"), os.path.join(pack, "optional", "ventoy.json.examples")]:
        try:
            data = vjson.load(target)
            errs, _ = vjson.validate(data)
            if errs:
                errors.extend(f"{target}: {e}" for e in errs)
        except (ValueError, OSError) as exc:
            errors.append(f"{target}: {exc}")

    try:
        check_theme(os.path.join(root, "theme", manifest["theme"]), manifest)
    except (ValueError, OSError) as exc:
        errors.append(str(exc))

    for cfg, need_ret in [(os.path.join(root, "ventoy_grub.cfg"), True),
                          (os.path.join(root, "plugin", "extra.cfg"), False)]:
        try:
            check_grub(cfg, need_ret)
        except (ValueError, OSError) as exc:
            errors.append(str(exc))

    for tpl in manifest["templates"]:
        p = os.path.join(root, tpl)
        if not os.path.isfile(p):
            errors.append(f"missing template: {tpl}")
            continue
        if tpl.endswith(".xml"):
            try:
                ET.parse(p)
            except ET.ParseError as exc:
                errors.append(f"{tpl}: XML parse error: {exc}")

    cfg = json.load(open(os.path.join(root, "ventoy.json"), encoding="utf-8"))
    theme_file = cfg.get("theme", {}).get("file", "")
    if theme_file != "/ventoy/theme/noctis/theme.txt":
        errors.append("ventoy.json theme.file mismatch")

    for e in errors:
        print("error:", e, file=sys.stderr)
    if errors:
        return 1
    print("pack ok: %s %s (%d templates, %d icon classes)" %
          (manifest["name"], manifest["version"], len(manifest["templates"]), len(manifest["classes"])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
