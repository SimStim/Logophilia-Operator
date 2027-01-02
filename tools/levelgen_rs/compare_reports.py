#!/usr/bin/env python3
"""Compare Rust and GDScript differential reports with numeric normalization."""
import json
import sys


def norm(value):
    if isinstance(value, bool):
        return value
    if isinstance(value, float):
        if value.is_integer():
            return int(value)
        return value
    if isinstance(value, list):
        return [norm(v) for v in value]
    if isinstance(value, dict):
        return {str(k): norm(v) for k, v in value.items()}
    return value


def diff(a, b, path=""):
    out = []
    if type(a) is not type(b):
        # Allow int/float normalized already; otherwise report type differences.
        if isinstance(a, (int, float)) and isinstance(b, (int, float)) and a == b:
            return out
        out.append(f"{path}: type {type(a).__name__} != {type(b).__name__}: {a!r} vs {b!r}")
        return out
    if isinstance(a, dict):
        for key in sorted(set(a) | set(b)):
            p = f"{path}.{key}" if path else key
            if key not in a:
                out.append(f"{p}: missing in Rust report")
            elif key not in b:
                out.append(f"{p}: missing in GDScript report")
            else:
                out.extend(diff(a[key], b[key], p))
    elif isinstance(a, list):
        if len(a) != len(b):
            out.append(f"{path}: length {len(a)} != {len(b)}")
        for i, (x, y) in enumerate(zip(a, b)):
            out.extend(diff(x, y, f"{path}[{i}]"))
    elif a != b:
        out.append(f"{path}: {a!r} != {b!r}")
    return out


def main():
    if len(sys.argv) != 3:
        print("usage: compare_reports.py <rust.json> <gdscript.json>", file=sys.stderr)
        return 2
    rust = norm(json.load(open(sys.argv[1])))
    gd = norm(json.load(open(sys.argv[2])))
    differences = diff(rust, gd)
    if differences:
        print(f"DIFFERENTIAL MISMATCH: {len(differences)} difference(s)")
        for d in differences[:200]:
            print("  " + d)
        if len(differences) > 200:
            print(f"  ... and {len(differences) - 200} more")
        return 1
    n = len(rust.get("levels", {}))
    print(f"DIFFERENTIAL OK: {n} level(s) match exactly")
    return 0


if __name__ == "__main__":
    sys.exit(main())
