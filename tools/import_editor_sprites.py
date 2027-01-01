#!/usr/bin/env python3
"""Import editor artwork from art-src/images/editors into assets/editors.

Source files are lossless square WebP portraits (intern, junior, editor,
senior, chief). They are resized to a 512px square lossless WebP for UI use;
art-src remains ground truth and is ignored by Godot via .gdignore.
Requires Pillow (offline art tooling only).
"""
from __future__ import annotations

import argparse
import pathlib
import sys

try:
    from PIL import Image
except ImportError as exc:  # pragma: no cover
    print("Pillow is required: pip install pillow", file=sys.stderr)
    raise SystemExit(1) from exc

ORDER = ["intern", "junior", "editor", "senior", "chief"]


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", default=str(root / "art-src" / "images" / "editors"))
    parser.add_argument("--out", default=str(root / "assets" / "editors"))
    parser.add_argument("--size", type=int, default=512)
    args = parser.parse_args()
    src_dir = pathlib.Path(args.src)
    out_dir = pathlib.Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    imported = 0
    for name in ORDER:
        src = src_dir / f"{name}.webp"
        if not src.exists():
            print(f"missing editor sprite: {src}", file=sys.stderr)
            return 1
        im = Image.open(src).convert("RGB")
        size = args.size
        im = im.resize((size, size), Image.Resampling.LANCZOS)
        out = out_dir / f"{name}.webp"
        im.save(out, format="WEBP", lossless=True, quality=100, method=6)
        print(f"{src.name}: {im.width}x{im.height} -> {out.relative_to(root)}")
        imported += 1
    print(f"imported {imported} editor sprites")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
