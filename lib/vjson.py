#!/usr/bin/env python3
"""ventoy.json validation and manipulation for ventoy-suite.

Ventoy's built-in JSON parser is deliberately simple: UTF-8, top-level object,
flat arrays of objects, no comments. This tool enforces that shape.
"""
import argparse
import copy
import difflib
import json
import os
import sys
import tempfile

KNOWN_KEYS = {
    "control", "theme", "menu_alias", "menu_class", "menu_label", "menu_tip",
    "menu_priority", "menu_hide", "menu_show", "default_menu_entry", "timeout",
    "display_mode", "power_mode", "keyboard_layout", "locale", "auto_install",
    "persistence", "plugin", "image_chain", "conf_replace", "dvd", "injection",
    "password", "exclusion", "boot_log", "last_chance", "skeleton", "VentoyPlugson",
    "menu_prefix_image", "menu_image",
}

ARRAY_KEYS = {
    "control", "menu_alias", "menu_class", "menu_label", "menu_priority",
    "menu_hide", "menu_show", "auto_install", "persistence", "image_chain",
    "conf_replace", "dvd", "injection", "exclusion", "boot_log", "skeleton",
    "menu_prefix_image", "menu_image",
}

OBJECT_KEYS = {"theme", "menu_tip", "password", "plugin", "last_chance", "VentoyPlugson"}


def load(path, required=True):
    if not os.path.isfile(path):
        if required:
            raise ValueError(f"file not found: {path}")
        return {}
    with open(path, "r", encoding="utf-8") as fh:
        raw = fh.read()
    if raw.lstrip().startswith("\ufeff"):
        raise ValueError("UTF-8 BOM is not supported by Ventoy")
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ValueError(f"invalid JSON at line {exc.lineno} col {exc.colno}: {exc.msg}") from exc
    if not isinstance(data, dict):
        raise ValueError("top-level JSON value must be an object")
    return data


def save(path, data):
    d = os.path.dirname(os.path.abspath(path))
    os.makedirs(d, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".ventoy-json-", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, indent=2)
            fh.write("\n")
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def validate(data, strict=False):
    errors, warnings = [], []
    for key, val in data.items():
        if key not in KNOWN_KEYS:
            (errors if strict else warnings).append(f"unknown key: {key}")
        if key in ARRAY_KEYS and not isinstance(val, list):
            errors.append(f"{key}: expected array")
        if key in OBJECT_KEYS and not isinstance(val, dict):
            errors.append(f"{key}: expected object")
        if key in ("control", "menu_hide", "menu_show"):
            if isinstance(val, list):
                for i, item in enumerate(val):
                    if not isinstance(item, dict) or len(item) != 1:
                        errors.append(f"{key}[{i}]: expected single-key object")
        if key == "menu_alias" and isinstance(val, list):
            for i, item in enumerate(val):
                if not isinstance(item, dict) or not ("image" in item or "dir" in item) or "alias" not in item:
                    errors.append(f"menu_alias[{i}]: needs alias and image or dir")
        if key == "menu_class" and isinstance(val, list):
            for i, item in enumerate(val):
                if not isinstance(item, dict) or "class" not in item:
                    errors.append(f"menu_class[{i}]: missing class")
        if key == "menu_tip" and isinstance(val, dict):
            tips = val.get("tips", [])
            if not isinstance(tips, list):
                errors.append("menu_tip.tips: expected array")
            else:
                for i, t in enumerate(tips):
                    if not isinstance(t, dict) or "tip" not in t:
                        errors.append(f"menu_tip.tips[{i}]: missing tip")
        if key == "theme" and isinstance(val, dict):
            f = val.get("file")
            if f is not None and not isinstance(f, (str, list)):
                errors.append("theme.file: expected string or array")
            if isinstance(f, list) and not all(isinstance(x, str) for x in f):
                errors.append("theme.file: array must contain strings")
        if key == "persistence" and isinstance(val, list):
            for i, item in enumerate(val):
                if not isinstance(item, dict) or "image" not in item or "backend" not in item:
                    errors.append(f"persistence[{i}]: needs image and backend")
                elif not isinstance(item["backend"], (str, list)):
                    errors.append(f"persistence[{i}].backend: expected string or array")
    return errors, warnings


def item_identity(item, key_fields):
    if not isinstance(item, dict):
        return None
    for f in key_fields:
        if f in item:
            return (f, item[f])
    if len(item) == 1:
        k = next(iter(item))
        if k.startswith("VTOY_"):
            return ("single", k)
    return None


def merge_arrays(base, patch, key_fields=("image", "dir", "key", "parent")):
    """Merge arrays by natural identity; fall back to wholesale replacement."""
    index = {}
    order = []
    for item in base:
        ident = item_identity(item, key_fields)
        if ident is None or ident in index:
            return copy.deepcopy(patch)
        index[ident] = copy.deepcopy(item)
        order.append(ident)
    for i, item in enumerate(patch):
        ident = item_identity(item, key_fields)
        if ident is None or ident not in index:
            ident = ident if ident is not None else ("index", i)
            if ident in index:
                return copy.deepcopy(patch)
            order.append(ident)
        index[ident] = copy.deepcopy(item)
    return [index[i] for i in order]


def deep_merge(base, patch):
    result = copy.deepcopy(base)
    for k, v in patch.items():
        if k in result and isinstance(result[k], dict) and isinstance(v, dict):
            result[k] = deep_merge(result[k], v)
        elif k in result and isinstance(result[k], list) and isinstance(v, list):
            result[k] = merge_arrays(result[k], v)
        else:
            result[k] = copy.deepcopy(v)
    return result


def main():
    ap = argparse.ArgumentParser(prog="vjson")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("validate")
    p.add_argument("file")
    p.add_argument("--strict", action="store_true")
    p = sub.add_parser("get")
    p.add_argument("file")
    p.add_argument("key")
    p.add_argument("--raw", action="store_true", help="print raw string without JSON quotes")
    p = sub.add_parser("set")
    p.add_argument("file")
    p.add_argument("key")
    p.add_argument("value", help="JSON value, or plain string if --string")
    p.add_argument("--string", action="store_true")
    p = sub.add_parser("delete")
    p.add_argument("file")
    p.add_argument("key")
    p = sub.add_parser("merge")
    p.add_argument("file")
    p.add_argument("patch")
    p.add_argument("--check", action="store_true", help="print merged result, do not write")
    p = sub.add_parser("diff")
    p.add_argument("file1")
    p.add_argument("file2")
    p = sub.add_parser("keys")
    p.add_argument("file")
    p = sub.add_parser("normalize")
    p.add_argument("file")
    args = ap.parse_args()

    try:
        if args.cmd == "validate":
            data = load(args.file)
            errors, warnings = validate(data, args.strict)
            for w in warnings:
                print(f"warning: {w}", file=sys.stderr)
            for e in errors:
                print(f"error: {e}", file=sys.stderr)
            if errors:
                return 1
            print("ok")
            return 0
        if args.cmd == "get":
            data = load(args.file)
            if args.key not in data:
                print(f"key not found: {args.key}", file=sys.stderr)
                return 1
            val = data[args.key]
            if args.raw and isinstance(val, str):
                print(val)
            else:
                print(json.dumps(val, ensure_ascii=False, indent=2))
            return 0
        if args.cmd == "keys":
            data = load(args.file)
            for k in sorted(data):
                print(k)
            return 0
        if args.cmd == "set":
            data = load(args.file, required=False)
            try:
                val = args.value if args.string else json.loads(args.value)
            except json.JSONDecodeError:
                val = args.value
            data[args.key] = val
            errors, _ = validate(data)
            if errors:
                for e in errors:
                    print(f"error: {e}", file=sys.stderr)
                return 1
            save(args.file, data)
            return 0
        if args.cmd == "delete":
            data = load(args.file)
            data.pop(args.key, None)
            save(args.file, data)
            return 0
        if args.cmd == "merge":
            base = load(args.file, required=False)
            patch = load(args.patch)
            merged = deep_merge(base, patch)
            errors, warnings = validate(merged)
            for w in warnings:
                print(f"warning: {w}", file=sys.stderr)
            if errors:
                for e in errors:
                    print(f"error: {e}", file=sys.stderr)
                return 1
            if args.check:
                print(json.dumps(merged, ensure_ascii=False, indent=2))
            else:
                save(args.file, merged)
            return 0
        if args.cmd == "diff":
            a = json.dumps(load(args.file1, required=False), ensure_ascii=False, indent=2, sort_keys=True).splitlines()
            b = json.dumps(load(args.file2, required=False), ensure_ascii=False, indent=2, sort_keys=True).splitlines()
            for line in difflib.unified_diff(a, b, fromfile=args.file1, tofile=args.file2, lineterm=""):
                print(line)
            return 0
        if args.cmd == "normalize":
            data = load(args.file)
            save(args.file, data)
            return 0
    except (ValueError, OSError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    return 1


if __name__ == "__main__":
    sys.exit(main())
