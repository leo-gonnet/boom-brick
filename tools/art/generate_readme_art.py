#!/usr/bin/env python3
"""Generate the README banner and the GitHub social preview from the game's logo and menu background.

Usage:
    python3 tools/art/generate_readme_art.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from generate_sprites import FONTS_OUT, PAL, draw_logo, draw_menu_background

DOCS = Path(__file__).resolve().parents[2] / "docs"
TAGLINE_FONT = FONTS_OUT / "passion_one" / "passion_one_bold.ttf"
TAGLINE = "Drop bombs. Blast crates. Be the last monkey standing."


def background(width, height):
    full = draw_menu_background((2304, 1296)).convert("RGB")
    scale = width / full.width
    full = full.resize((width, round(full.height * scale)), Image.LANCZOS)
    top = max(0, round(full.height * 0.42) - height // 2)
    return full.crop((0, top, width, top + height))


def paste_logo(img, logo_width, center_y):
    logo = draw_logo((1200, 440))
    logo = logo.resize((logo_width, round(logo.height * logo_width / logo.width)), Image.LANCZOS)
    img.paste(logo, ((img.width - logo.width) // 2, center_y - logo.height // 2), logo)


def draw_tagline(img, center_y, size):
    font = ImageFont.truetype(str(TAGLINE_FONT), size)
    draw = ImageDraw.Draw(img)
    left, top, right, bottom = draw.textbbox((0, 0), TAGLINE, font=font)
    x = (img.width - (right - left)) // 2 - left
    y = center_y - (bottom - top) // 2 - top
    draw.text((x, y), TAGLINE, font=font, fill=PAL["white"], stroke_width=max(3, size // 9), stroke_fill=PAL["ink"])


def main():
    banner = background(1280, 360)
    paste_logo(banner, 820, 180)
    banner.save(DOCS / "banner.png", optimize=True)

    preview = background(1280, 640)
    paste_logo(preview, 940, 280)
    draw_tagline(preview, 500, 46)
    preview.save(DOCS / "social-preview.png", optimize=True)
    print("done:", DOCS)


if __name__ == "__main__":
    main()
