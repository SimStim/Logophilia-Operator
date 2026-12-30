#!/usr/bin/env python3
"""Import genre illustrations and manuscript sprites from art-src/images/genres.

Genre illustrations (romance, adventure, thriller, children, sf, literary)
are resized to 512x512 lossless WebP under assets/genres/<genre>.webp.
Manuscript sources "manuscript alpha <color>.webp" are alpha-cropped and
resized to <=256px lossless WebP as assets/genres/manuscript_<color>.webp.
Runtime genre-to-color wiring lives in src/presentation/genre_art.gd.
Requires Pillow (offline art tooling only).
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

try:
    from PIL import Image
except ImportError as exc:  # pragma: no cover
    print("Pillow is required: pip install pillow", file=sys.stderr)
    raise SystemExit(1) from exc

GENRES = ["romance", "adventure", "thriller", "children", "sf", "literary"]
MANUSCRIPT_RE = re.compile(r"^manuscript alpha (?P<color>[a-z]+)\.webp$", re.IGNORECASE)
ALPHA_CROP_THRESHOLD = 8


def save_lossless_webp(image: Image.Image, path: pathlib.Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="WEBP", lossless=True, quality=100, method=6)


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", default=str(root / "art-src" / "images" / "genres"))
    parser.add_argument("--out", default=str(root / "assets" / "genres"))
    args = parser.parse_args()
    src_dir = pathlib.Path(args.src)
    out_dir = pathlib.Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    for genre in GENRES:
        src = src_dir / f"{genre}.webp"
        if not src.exists():
            print(f"missing genre sprite: {src}", file=sys.stderr)
            return 1
        im = Image.open(src).convert("RGB").resize((512, 512), Image.Resampling.LANCZOS)
        out = out_dir / f"{genre}.webp"
        save_lossless_webp(im, out)
        print(f"{src.name} -> {im.width}x{im.height} -> {out.relative_to(root)}")

    manuscript_count = 0
    for path in sorted(src_dir.glob("manuscript alpha *.webp")):
        match = MANUSCRIPT_RE.match(path.name)
        if not match:
            continue
        color = match.group("color").strip().lower()
        rgba = Image.open(path).convert("RGBA")
        alpha = rgba.getchannel("A").point(lambda a: 255 if a > ALPHA_CROP_THRESHOLD else 0)
        box = alpha.getbbox()
        if box is not None:
            rgba = rgba.crop(box)
        max_side = max(rgba.size)
        if max_side > 256:
            scale = 256.0 / float(max_side)
            new_size = (max(1, round(rgba.width * scale)), max(1, round(rgba.height * scale)))
            rgba = rgba.resize(new_size, Image.Resampling.LANCZOS)
        out = out_dir / f"manuscript_{color}.webp"
        save_lossless_webp(rgba, out)
        print(f"{path.name} -> {rgba.width}x{rgba.height} -> {out.relative_to(root)}")
        manuscript_count += 1
    if manuscript_count != 6:
        print(f"expected 6 manuscript colour sprites, found {manuscript_count}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
