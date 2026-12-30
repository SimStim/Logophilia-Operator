#!/usr/bin/env python3
"""Import cropped car sprites from art-src/images/cars into assets/cars.

Source files are named "<Design> alpha <color>.webp" (lossless WebP, alpha,
front facing up). Each sprite is cropped to its non-transparent alpha bounding
box and written losslessly as assets/cars/<design>_<color>.webp using the
source hue suffix. Runtime logical colour IDs (`color-1`..`color-6`) map to
these visible hues centrally in src/themes/default_palette.gd.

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

PATTERN = re.compile(r"^(?P<design>.+?) alpha (?P<color>[a-z]+)\.webp$", re.IGNORECASE)
ALPHA_CROP_THRESHOLD = 8


def crop_to_alpha(image: Image.Image, threshold: int = ALPHA_CROP_THRESHOLD) -> Image.Image:
    rgba = image.convert("RGBA")
    alpha = rgba.getchannel("A").point(lambda a: 255 if a > threshold else 0)
    box = alpha.getbbox()
    if box is None:
        raise ValueError("image has no visible pixels")
    return rgba.crop(box)


def save_lossless_webp(image: Image.Image, path: pathlib.Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="WEBP", lossless=True, quality=100, method=6)


def main() -> int:
    root = pathlib.Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--src", default=str(root / "art-src" / "images" / "cars"))
    parser.add_argument("--out", default=str(root / "assets" / "cars"))
    args = parser.parse_args()

    src_dir = pathlib.Path(args.src)
    out_dir = pathlib.Path(args.out)
    files = sorted(src_dir.glob("*.webp"))
    entries: list[tuple[str, str, pathlib.Path]] = []
    for path in files:
        match = PATTERN.match(path.name)
        if not match:
            continue
        design = match.group("design").strip().lower()
        color = match.group("color").strip().lower()
        entries.append((design, color, path))
    if not entries:
        print(f"no car sprites found in {src_dir}", file=sys.stderr)
        return 1

    for design, color, path in entries:
        image = Image.open(path)
        cropped = crop_to_alpha(image)
        out_path = out_dir / f"{design}_{color}.webp"
        save_lossless_webp(cropped, out_path)
        print(
            f"{path.name}: {image.width}x{image.height} -> crop "
            f"{cropped.width}x{cropped.height} (ratio {cropped.height / cropped.width:.3f}) "
            f"-> {out_path.relative_to(root)}"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
