#!/usr/bin/env python3
"""Generate the Boom Brick V1 sprites (players are chibi monkeys).

Everything is drawn at 2x (128 px per cell) with flat masks, then reduced to
64 px with LANCZOS for clean antialiasing.

Usage:
    python3 tools/art/generate_sprites.py            # sprites + previews
    python3 tools/art/generate_sprites.py --no-preview
"""
import math
import random
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "game" / "assets" / "sprites"
FONTS_OUT = ROOT / "game" / "assets" / "fonts"
ART = ROOT / "tools" / "art"
SRC_FONTS = ROOT / "Squib" / "fonts"
LOGO_FONT = SRC_FONTS / "Luckiest_Guy" / "LuckiestGuy-Regular.ttf"

CELL = 64
S = 2               # supersampling factor
HI = CELL * S       # 128: drawing size of one cell
OUTLINE = 3 * S     # outline thickness at hi-res

# --------------------------------------------------------------------------
# Palette (shared by every sprite)
# --------------------------------------------------------------------------
PAL = {
    "ink": "#2B1D2E",        # outline, pupils
    "white": "#FFFFFF",
    "cream": "#FFF4D6",

    "grass": "#9BD25A",
    "grass_alt": "#8CC84E",
    "grass_dark": "#74B23E",
    "grass_light": "#B9E27F",

    "stone": "#8E9DB4",
    "stone_light": "#B9C5D8",
    "stone_dark": "#66758F",
    "stone_deep": "#4A566E",
    "moss": "#5DAA3C",
    "moss_light": "#86C94F",

    "wood": "#E58A3A",
    "wood_light": "#F7B469",
    "wood_dark": "#B65E26",
    "wood_deep": "#86401C",
    "nail": "#5A3A2A",

    "bomb": "#33304A",
    "bomb_light": "#615D80",
    "fuse": "#D6B07A",
    "spark_core": "#FFF6B0",
    "spark": "#FFD93D",
    "spark_out": "#FF8C1A",

    "smoke": "#C9CCD6",
    "smoke_light": "#ECEEF3",
    "smoke_dark": "#9599A8",

    "badge_bomb": "#9361DB",
    "badge_flame": "#FF6A3D",
    "badge_speed": "#25B8E0",
    "badge_glove": "#F25AB4",
    "badge_skate": "#FFC233",

    # explosion ramp, hot -> cold (white core ... dark red edge)
    "fire_ink": "#5C1A2B",

    "sky_top": "#5EC8F2",
    "sky_bottom": "#D7F5FF",
    "hill_far": "#9ED67A",
    "hill_mid": "#6DBE57",
    "hill_near": "#46A048",
    "jungle_dark": "#2F7A3E",
    "leaf": "#3E9A45",
    "leaf_light": "#62C15A",
}

PLAYERS = {
    #          body       light      dark
    "red":    ("#EE4B4B", "#FF8A80", "#B02A3A"),
    "blue":   ("#3F86F0", "#86B8FF", "#2552AE"),
    "green":  ("#21B573", "#6FE0A8", "#14805A"),
    "yellow": ("#FFCC33", "#FFE88A", "#D99A12"),
}


def rgba(c, a=255):
    if isinstance(c, tuple):
        return c if len(c) == 4 else tuple(c) + (a,)
    c = c.lstrip("#")
    return (int(c[0:2], 16), int(c[2:4], 16), int(c[4:6], 16), a)


def shade(c, f):
    """Multiply (f<1) or lighten toward white (f>1)."""
    r, g, b, a = rgba(c) if isinstance(c, str) else c
    if f < 1:
        return (int(r * f), int(g * f), int(b * f), a)
    t = f - 1
    return (int(r + (255 - r) * t), int(g + (255 - g) * t), int(b + (255 - b) * t), a)


# --------------------------------------------------------------------------
# Mask helpers
# --------------------------------------------------------------------------
def mask(size):
    m = Image.new("L", size, 0)
    return m, ImageDraw.Draw(m)


def dilate(m, px):
    if px <= 0:
        return m
    # Two passes of a small filter are faster than one huge filter.
    out = m
    left = px
    while left > 0:
        step = min(left, 3)
        out = out.filter(ImageFilter.MaxFilter(step * 2 + 1))
        left -= step
    return out


def erode(m, px):
    out = m
    left = px
    while left > 0:
        step = min(left, 3)
        out = out.filter(ImageFilter.MinFilter(step * 2 + 1))
        left -= step
    return out


def shift(m, dx, dy):
    out = Image.new("L", m.size, 0)
    out.paste(m, (dx, dy))
    return out


def inter(a, b):
    return ImageChops.multiply(a, b)


def minus(a, b):
    return ImageChops.subtract(a, b)


def union(a, b):
    return ImageChops.lighter(a, b)


def paint(img, m, color, alpha=255):
    col = rgba(color) if isinstance(color, str) else color
    layer = Image.new("RGBA", img.size, col[:3] + (255,))
    a = m if alpha == 255 else m.point(lambda v: v * alpha // 255)
    layer.putalpha(a)
    img.alpha_composite(layer)


def outlined(img, m, fill, width=OUTLINE, ink=None):
    paint(img, dilate(m, width), ink or PAL["ink"])
    paint(img, m, fill)


def soft(m, radius):
    return m.filter(ImageFilter.GaussianBlur(radius))


def top_highlight(img, m, color, depth, alpha=150, blur=2):
    band = minus(m, shift(m, 0, depth))
    paint(img, inter(soft(band, blur), m), color, alpha)


def bottom_shade(img, m, color, depth, alpha=140, blur=2):
    band = minus(m, shift(m, 0, -depth))
    paint(img, inter(soft(band, blur), m), color, alpha)


def down(img, size=None):
    w, h = img.size
    size = size or (w // S, h // S)
    return img.resize(size, Image.LANCZOS)


def new(w=HI, h=HI):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def save(img, name):
    OUT.mkdir(parents=True, exist_ok=True)
    img.save(OUT / name, optimize=True)
    return OUT / name


# --------------------------------------------------------------------------
# Tiles
# --------------------------------------------------------------------------
def draw_floor(base, seed):
    img = Image.new("RGBA", (HI, HI), rgba(base))
    rnd = random.Random(seed)
    d = ImageDraw.Draw(img)
    # soft blotches
    blot, bd = mask((HI, HI))
    for _ in range(7):
        x, y, r = rnd.randint(10, 118), rnd.randint(10, 118), rnd.randint(8, 16)
        bd.ellipse((x - r, y - r * 0.7, x + r, y + r * 0.7), fill=255)
    paint(img, soft(blot, 6), PAL["grass_light"], 45)
    # grass tufts (kept away from the edges so tiles stay seamless)
    for _ in range(9):
        x, y = rnd.randint(14, 114), rnd.randint(16, 112)
        for k in (-4, 0, 4):
            h = rnd.randint(6, 10)
            d.line((x + k, y, x + k + k // 2, y - h), fill=rgba(PAL["grass_dark"]), width=3)
    for _ in range(5):
        x, y = rnd.randint(12, 116), rnd.randint(12, 116)
        d.ellipse((x - 2, y - 2, x + 2, y + 2), fill=rgba(PAL["grass_light"]))
    return down(img)


def block_masks():
    body, bd = mask((HI, HI))
    bd.rounded_rectangle((OUTLINE, OUTLINE, HI - 1 - OUTLINE, HI - 1 - OUTLINE), radius=14, fill=255)
    top, td = mask((HI, HI))
    td.rounded_rectangle((OUTLINE, OUTLINE, HI - 1 - OUTLINE, 44), radius=14, fill=255)
    top = inter(top, body)
    return body, top


def draw_wall(dark=False):
    img = new()
    body, top = block_masks()
    face = minus(body, top)
    k = 0.78 if dark else 1.0
    stone = shade(PAL["stone"], k)
    stone_light = shade(PAL["stone_light"], k)
    stone_dark = shade(PAL["stone_dark"], k)
    stone_deep = shade(PAL["stone_deep"], k)

    paint(img, dilate(body, OUTLINE), PAL["ink"])
    paint(img, face, stone)
    paint(img, top, stone_light)
    # edge between top and front face
    edge, ed = mask((HI, HI))
    ed.rectangle((0, 42, HI, 47), fill=255)
    paint(img, inter(edge, body), stone_dark)

    d = ImageDraw.Draw(img)
    if dark:
        # border: stacked bricks pattern on the face
        ink = stone_deep
        for y in (70, 96):
            d.line((12, y, 116, y), fill=ink, width=4)
        for x in (40, 88):
            d.line((x, 47, x, 70), fill=ink, width=4)
        for x in (64,):
            d.line((x, 70, x, 96), fill=ink, width=4)
        for x in (40, 88):
            d.line((x, 96, x, 118), fill=ink, width=4)
        # highlights on the top of each stone row
        for y in (50, 74, 100):
            d.line((14, y, 114, y), fill=shade(stone, 1.18), width=2)
    else:
        # chunky stone with a couple of cracks
        ink = stone_deep
        d.line((30, 62, 40, 76, 36, 88), fill=ink, width=4, joint="curve")
        d.line((84, 96, 96, 86, 108, 92), fill=ink, width=4, joint="curve")
        d.line((70, 58, 76, 66), fill=ink, width=3)
        # pebble highlights
        for (x, y) in ((58, 82), (92, 64), (46, 104)):
            d.ellipse((x - 5, y - 4, x + 5, y + 4), fill=stone_light)
            d.ellipse((x - 5, y - 1, x + 5, y + 5), fill=stone_dark)
            d.ellipse((x - 4, y - 4, x + 4, y + 2), fill=stone_light)
        # top face speckles
        for (x, y) in ((34, 22), (86, 18), (100, 30)):
            d.ellipse((x - 4, y - 3, x + 4, y + 3), fill=shade(stone_light, 1.25))
        # moss on the top-left and dripping on the face
        moss, md = mask((HI, HI))
        md.ellipse((2, 2, 50, 30), fill=255)
        md.ellipse((26, 26, 50, 56), fill=255)
        md.ellipse((8, 22, 26, 62), fill=255)
        md.ellipse((84, 100, 140, 140), fill=255)
        moss = inter(moss, body)
        paint(img, moss, PAL["moss"])
        top_highlight(img, moss, PAL["moss_light"], 6, alpha=255, blur=1)
    bottom_shade(img, body, stone_deep, 12, alpha=150)
    top_highlight(img, top, "#FFFFFF", 6, alpha=90)
    return down(img)


def draw_brick():
    """Wooden crate: planks, frame and a diagonal brace. Reads as breakable."""
    img = new()
    body, top = block_masks()
    paint(img, dilate(body, OUTLINE), PAL["ink"])
    paint(img, body, PAL["wood"])
    paint(img, top, PAL["wood_light"])
    d = ImageDraw.Draw(img)
    # plank lines on the front face
    for y in (68, 92):
        d.line((14, y, 114, y), fill=rgba(PAL["wood_dark"]), width=3)
    # wood grain
    rnd = random.Random(7)
    for _ in range(8):
        x, y = rnd.randint(22, 100), rnd.randint(52, 112)
        d.line((x, y, x + rnd.randint(8, 16), y), fill=shade(PAL["wood_dark"], 1.1), width=2)
    # frame + diagonal brace
    frame, fd = mask((HI, HI))
    fd.rectangle((0, 44, HI, 56), fill=255)          # top rail
    fd.rectangle((0, 108, HI, HI), fill=255)         # bottom rail
    fd.rectangle((0, 44, 20, HI), fill=255)          # left post
    fd.rectangle((108, 44, HI, HI), fill=255)        # right post
    fd.polygon([(18, 104), (30, 108), (110, 58), (98, 52)], fill=255)  # brace
    frame = inter(frame, body)
    paint(img, dilate(frame, 2), PAL["wood_deep"])
    paint(img, frame, PAL["wood_light"])
    paint(img, minus(frame, shift(frame, 0, -3)), PAL["wood_dark"], 200)
    # top face boards
    d.line((44, 10, 44, 42), fill=rgba(PAL["wood"]), width=3)
    d.line((84, 10, 84, 42), fill=rgba(PAL["wood"]), width=3)
    # edge between top and face
    d.line((8, 44, 120, 44), fill=rgba(PAL["wood_deep"]), width=3)
    # nails
    for (x, y) in ((12, 50), (116, 50), (12, 114), (116, 114)):
        d.ellipse((x - 3, y - 3, x + 3, y + 3), fill=rgba(PAL["nail"]))
    bottom_shade(img, body, PAL["wood_deep"], 10, alpha=140)
    top_highlight(img, top, "#FFFFFF", 6, alpha=90)
    return down(img)


# --------------------------------------------------------------------------
# Bomb
# --------------------------------------------------------------------------
def draw_spark(size_hi, cx, cy, r, img=None):
    own = img is None
    if own:
        img = new(size_hi, size_hi)
    pts_out, pts_in = [], []
    n = 8
    for i in range(n * 2):
        a = math.pi * i / n - math.pi / 2
        rr = r if i % 2 == 0 else r * 0.45
        pts_out.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
        rr2 = r * 0.62 if i % 2 == 0 else r * 0.3
        pts_in.append((cx + rr2 * math.cos(a), cy + rr2 * math.sin(a)))
    d = ImageDraw.Draw(img)
    d.polygon(pts_out, fill=rgba(PAL["spark_out"]))
    d.polygon(pts_in, fill=rgba(PAL["spark"]))
    c = r * 0.22
    d.ellipse((cx - c, cy - c, cx + c, cy + c), fill=rgba(PAL["spark_core"]))
    return img


def draw_bomb(with_spark=False):
    img = new()
    cx, cy, r = 62, 74, 40
    body, bd = mask((HI, HI))
    bd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    # cap (fuse holder), tilted toward the top-right
    cap, cd = mask((HI, HI))
    cd.polygon([(78, 28), (96, 38), (88, 52), (70, 42)], fill=255)
    # fuse
    fuse, fd = mask((HI, HI))
    fd.line((86, 34, 94, 22, 104, 16, 110, 18), fill=255, width=6, joint="curve")

    paint(img, dilate(union(union(body, cap), fuse), OUTLINE), PAL["ink"])
    paint(img, fuse, PAL["fuse"])
    paint(img, cap, PAL["bomb_light"])
    paint(img, body, PAL["bomb"])
    bottom_shade(img, body, "#000000", 10, alpha=110)
    # glossy highlight
    hl, hd = mask((HI, HI))
    hd.ellipse((cx - 28, cy - 30, cx - 4, cy - 12), fill=255)
    paint(img, soft(hl, 2), PAL["bomb_light"], 255)
    hl2, hd2 = mask((HI, HI))
    hd2.ellipse((cx - 24, cy - 27, cx - 14, cy - 20), fill=255)
    paint(img, hl2, "#FFFFFF", 220)
    if with_spark:
        draw_spark(HI, 110, 17, 12, img)
    return down(img)


# --------------------------------------------------------------------------
# Players: chibi monkeys (big head, tiny body, coloured bandana + shirt)
# --------------------------------------------------------------------------
FUR = ("#8A5A3B", "#B07A50", "#5E3A26")        # fur, fur light, fur dark
SKIN = ("#F6D3A4", "#FFE8C6", "#D9A877")       # face mask, light, dark
BLUSH = "#FF8F8F"


def draw_monkey(color, facing, sz=HI, head_only=False):
    """facing: down, up, left, right. Coordinates are written for a 128 canvas.

    Left is the mirror of right. The head is ~72 % of the sprite height.
    """
    if facing == "left":
        return draw_monkey(color, "right", sz, head_only).transpose(Image.FLIP_LEFT_RIGHT)
    body_c, light_c, dark_c = PLAYERS[color] if isinstance(color, str) else color
    fur, fur_l, fur_d = FUR
    skin, skin_l, skin_d = SKIN
    k = sz / 128.0

    def P(*v):
        return tuple(x * k for x in v)

    def ell(d, cx, cy, rx, ry):
        d.ellipse(P(cx - rx, cy - ry, cx + rx, cy + ry), fill=255)

    ow = max(2, round(OUTLINE * k))
    img = new(sz, sz)
    side = facing == "right"
    # head position: centred, a bit higher when only the head is drawn
    hx, hy, hr = 64, (60 if head_only else 50), (46 if head_only else 41)
    hk = hr / 41.0                       # head features scale with the head

    def H(x, y):                        # head-local -> canvas
        return hx + x * hk, hy + y * hk

    # ---- body group (shirt, arms, feet, tail) ----------------------------
    if not head_only:
        tail, td = mask((sz, sz))
        if facing == "up":
            td.line(P(64, 110, 70, 118, 82, 116, 86, 104, 78, 98, 72, 104), fill=255,
                    width=round(6 * k), joint="curve")
        elif side:
            td.line(P(44, 108, 30, 112, 20, 104, 22, 92, 32, 92, 32, 100), fill=255,
                    width=round(6 * k), joint="curve")
        else:
            td.line(P(82, 108, 98, 110, 108, 100, 104, 90, 96, 92, 98, 98), fill=255,
                    width=round(6 * k), joint="curve")
        shirt, sd = mask((sz, sz))
        bx = 4 if side else 0
        sd.rounded_rectangle(P(44 + bx, 84, 84 + bx, 114), radius=12 * k, fill=255)
        arms, ad = mask((sz, sz))
        if side:
            ell(ad, 74, 100, 7, 9)
        else:
            ell(ad, 41, 99, 7, 9)
            ell(ad, 87, 99, 7, 9)
        feet, fd = mask((sz, sz))
        if side:
            ell(fd, 58, 117, 10, 6)
            ell(fd, 80, 117, 10, 6)
        else:
            ell(fd, 52, 117, 9, 6)
            ell(fd, 76, 117, 9, 6)
        paint(img, dilate(union(union(union(tail, shirt), arms), feet), ow), PAL["ink"])
        paint(img, tail, fur)
        paint(img, feet, skin_d)
        top_highlight(img, feet, skin_l, round(3 * k), alpha=160, blur=k)
        paint(img, shirt, body_c)
        top_highlight(img, shirt, light_c, round(8 * k), alpha=150, blur=2 * k)
        bottom_shade(img, shirt, dark_c, round(6 * k), alpha=170, blur=2 * k)
        # arms get their own thin outline so they read over the shirt
        paint(img, dilate(arms, max(1, ow // 2)), PAL["ink"])
        paint(img, arms, fur)
        hands, hd_ = mask((sz, sz))
        if side:
            ell(hd_, 75, 104, 5, 5)
        else:
            ell(hd_, 41, 104, 5, 5)
            ell(hd_, 87, 104, 5, 5)
        paint(img, inter(hands, arms), skin)

    # ---- head group --------------------------------------------------------
    head, hd = mask((sz, sz))
    hd.ellipse(P(hx - hr, hy - hr * 0.96, hx + hr, hy + hr * 0.96), fill=255)
    ears, ed = mask((sz, sz))
    inner_ears, ied = mask((sz, sz))
    if facing == "down":
        ear_pts = [(-40, 4), (40, 4)]
    elif facing == "up":
        ear_pts = [(-40, 2), (40, 2)]
    else:
        ear_pts = []                     # side ear is drawn on the head below
    for (ex, ey) in ear_pts:
        cx, cy = H(ex, ey)
        ell(ed, cx, cy, 13 * hk, 13 * hk)
        if facing != "up":
            ell(ied, cx, cy, 7.5 * hk, 7.5 * hk)
    # bandana: band across the forehead, knot + tails at the back
    band, bnd = mask((sz, sz))
    by0, by1 = H(0, -32)[1], H(0, -17)[1]
    if facing == "down":
        bnd.polygon([P(0, by0 + 4 * hk), P(128, by0 + 4 * hk), P(128, by1 + 4 * hk), P(0, by1 + 4 * hk)], fill=255)
    elif facing == "up":
        bnd.polygon([P(0, by0 + 2 * hk), P(128, by0 + 2 * hk), P(128, by1 + 2 * hk), P(0, by1 + 2 * hk)], fill=255)
    else:
        # tilted band on the side view, lower at the front
        bnd.polygon([P(0, by0 - 2 * hk), P(128, by0 + 8 * hk), P(128, by1 + 8 * hk), P(0, by1 - 2 * hk)], fill=255)
    band = inter(band, head)
    tails, tld = mask((sz, sz))
    if facing == "up":
        kx, ky = H(0, -22)
        tld.polygon([P(kx - 2, ky), P(kx - 20 * hk, ky + 14 * hk), P(kx - 12 * hk, ky + 20 * hk)], fill=255)
        tld.polygon([P(kx + 2, ky), P(kx + 20 * hk, ky + 14 * hk), P(kx + 12 * hk, ky + 20 * hk)], fill=255)
        ell(tld, kx, ky, 7 * hk, 6 * hk)
    elif side:
        kx, ky = H(-38, -24)
        tld.polygon([P(kx + 4, ky - 4), P(kx - 18 * hk, ky - 10 * hk), P(kx - 14 * hk, ky + 2 * hk)], fill=255)
        tld.polygon([P(kx + 4, ky + 2), P(kx - 16 * hk, ky + 12 * hk), P(kx - 8 * hk, ky + 18 * hk)], fill=255)
        ell(tld, kx, ky, 7 * hk, 7 * hk)
    else:
        # front: knot tails peek out behind the head on the right
        kx, ky = H(36, -26)
        tld.polygon([P(kx, ky - 4 * hk), P(kx + 20 * hk, ky - 14 * hk), P(kx + 16 * hk, ky - 2 * hk)], fill=255)
        tld.polygon([P(kx, ky + 2 * hk), P(kx + 18 * hk, ky + 8 * hk), P(kx + 10 * hk, ky + 14 * hk)], fill=255)

    if facing == "down":
        # tails behind the head: outline + paint first
        paint(img, dilate(tails, ow), PAL["ink"])
        paint(img, tails, body_c)
        paint(img, minus(tails, shift(tails, 0, -round(3 * k))), dark_c, 200)
    paint(img, dilate(union(head, ears), ow), PAL["ink"])
    paint(img, ears, fur)
    paint(img, inner_ears, skin)
    if facing != "up":
        # keep a dark seam between ears and head
        paint(img, minus(dilate(head, max(1, ow // 2)), head), PAL["ink"])
    paint(img, head, fur)
    top_highlight(img, head, fur_l, round(10 * k * hk), alpha=200, blur=3 * k)
    bottom_shade(img, head, fur_d, round(8 * k * hk), alpha=150, blur=2 * k)

    if side:
        sear, sed = mask((sz, sz))
        ell(sed, *H(-16, 6), 11 * hk, 12 * hk)
        sin_, sid = mask((sz, sz))
        ell(sid, *H(-15, 6), 6 * hk, 7 * hk)
        paint(img, dilate(sear, max(1, ow // 2)), PAL["ink"])
        paint(img, sear, fur)
        paint(img, sin_, skin)

    # face mask (heart shape: two eye circles + muzzle)
    face, fcd = mask((sz, sz))
    if facing == "down":
        for ex in (-14, 14):
            ell(fcd, *H(ex, 0), 17 * hk, 18 * hk)
        ell(fcd, *H(0, 18), 27 * hk, 18 * hk)
        eyes = [(-13, 2, 0), (13, 2, 0)]
    elif side:
        ell(fcd, *H(10, 0), 15 * hk, 18 * hk)
        ell(fcd, *H(30, 0), 11 * hk, 17 * hk)
        ell(fcd, *H(25, 18), 22 * hk, 16 * hk)
        eyes = [(10, 2, 0), (32, 2, 1)]       # far eye is narrower
    else:
        eyes = []
    if facing != "up":
        face = inter(face, head)
        paint(img, face, skin)
        top_highlight(img, face, skin_l, round(5 * k * hk), alpha=180, blur=2 * k)
        d = ImageDraw.Draw(img)
        for (ex, ey, far) in eyes:
            cx, cy = H(ex, ey)
            rx = (7.5 if far else 9) * hk
            ry = 11 * hk
            d.ellipse(P(cx - rx, cy - ry, cx + rx, cy + ry), fill=rgba(PAL["ink"]))
            lx = 3 if side else 0
            d.ellipse(P(cx - 4.5 * hk + lx * hk, cy - 8 * hk, cx + 1.5 * hk + lx * hk, cy - 2 * hk),
                      fill=rgba(PAL["white"]))
            d.ellipse(P(cx + 2 * hk + lx * hk, cy + 3 * hk, cx + 5 * hk + lx * hk, cy + 6 * hk),
                      fill=rgba(PAL["white"]))
        blush, bld = mask((sz, sz))
        if facing == "down":
            nx, ny = H(0, 16)
            for bxx in (-24, 24):
                ell(bld, *H(bxx, 15), 6 * hk, 3.5 * hk)
            smile = (nx - 7 * hk, ny + 2 * hk, nx + 7 * hk, ny + 12 * hk)
        else:
            nx, ny = H(36, 16)
            ell(bld, *H(16, 16), 6 * hk, 3.5 * hk)
            smile = (nx - 12 * hk, ny + 2 * hk, nx + 2 * hk, ny + 12 * hk)
        paint(img, inter(blush, face), BLUSH, 170)
        for nxo in (-3, 3):
            d.ellipse(P(nx + nxo * hk - 1.8 * hk, ny - 1.5 * hk, nx + nxo * hk + 1.8 * hk, ny + 1.5 * hk),
                      fill=rgba(PAL["ink"]))
        d.arc(P(*smile), 20, 160, fill=rgba(PAL["ink"]), width=max(2, round(3 * k * hk)))
    else:
        # back of the head: a lighter swirl of fur
        sw, swd = mask((sz, sz))
        ell(swd, *H(0, 8), 12 * hk, 10 * hk)
        paint(img, soft(sw, 3 * k), fur_l, 150)

    # bandana on top of the head
    paint(img, dilate(band, max(1, ow // 2)), PAL["ink"])
    paint(img, band, body_c)
    top_highlight(img, band, light_c, round(4 * k * hk), alpha=200, blur=k)
    bottom_shade(img, band, dark_c, round(4 * k * hk), alpha=200, blur=k)
    if facing != "down":
        paint(img, dilate(tails, ow), PAL["ink"])
        paint(img, tails, body_c)
        paint(img, minus(tails, shift(tails, 0, -round(3 * k))), dark_c, 200)
    return img


def draw_player_sheet(color):
    sheet = Image.new("RGBA", (CELL * 4, CELL), (0, 0, 0, 0))
    for i, facing in enumerate(("down", "up", "left", "right")):
        sheet.paste(down(draw_monkey(color, facing)), (i * CELL, 0))
    return sheet


def draw_dead():
    img = new()
    # little monkey tail curling out of the puff (drawn first, puff covers its base)
    tail, td = mask((HI, HI))
    td.line((90, 56, 100, 38, 112, 26, 122, 30, 120, 42, 110, 40), fill=255, width=7, joint="curve")
    paint(img, dilate(tail, OUTLINE), PAL["ink"])
    paint(img, tail, FUR[0])
    puff, pd = mask((HI, HI))
    for (x, y, r) in ((44, 76, 26), (80, 72, 28), (62, 50, 26), (96, 92, 18),
                      (30, 96, 18), (62, 96, 24)):
        pd.ellipse((x - r, y - r, x + r, y + r), fill=255)
    paint(img, dilate(puff, OUTLINE), PAL["ink"])
    paint(img, puff, PAL["smoke"])
    bottom_shade(img, puff, PAL["smoke_dark"], 12, alpha=200)
    hl, hd = mask((HI, HI))
    for (x, y, r) in ((54, 42, 11), (36, 66, 8), (78, 58, 9)):
        hd.ellipse((x - r, y - r, x + r, y + r), fill=255)
    paint(img, soft(hl, 2), PAL["smoke_light"], 230)
    # small wisps
    d = ImageDraw.Draw(img)
    for (x, y, r) in ((22, 52, 5), (14, 36, 4)):
        d.ellipse((x - r - 2, y - r - 2, x + r + 2, y + r + 2), fill=rgba(PAL["ink"]))
        d.ellipse((x - r, y - r, x + r, y + r), fill=rgba(PAL["smoke_light"]))
    # X eyes
    for ex in (52, 74):
        d.line((ex - 6, 70, ex + 6, 82), fill=rgba(PAL["smoke_dark"]), width=4)
        d.line((ex - 6, 82, ex + 6, 70), fill=rgba(PAL["smoke_dark"]), width=4)
    return down(img)


# --------------------------------------------------------------------------
# Power-ups
# --------------------------------------------------------------------------
def badge(color):
    img = new()
    m, md = mask((HI, HI))
    md.rounded_rectangle((10, 10, 118, 118), radius=28, fill=255)
    paint(img, dilate(m, OUTLINE), PAL["ink"])
    paint(img, m, color)
    inner, idd = mask((HI, HI))
    idd.rounded_rectangle((18, 18, 110, 110), radius=22, fill=255)
    paint(img, minus(m, inner), shade(color, 0.8))
    gloss, gd = mask((HI, HI))
    gd.rounded_rectangle((22, 20, 106, 54), radius=18, fill=255)
    paint(img, soft(gloss, 2), "#FFFFFF", 70)
    bottom_shade(img, m, shade(color, 0.6), 10, alpha=170)
    return img


def icon_layer(img, m, fill):
    """White icon with dark outline on a badge."""
    paint(img, dilate(m, 5), PAL["ink"])
    paint(img, m, fill)


def draw_powerup_bomb():
    img = badge(PAL["badge_bomb"])
    m, md = mask((HI, HI))
    md.ellipse((26, 44, 80, 98), fill=255)
    md.polygon([(60, 40), (74, 48), (68, 58), (54, 50)], fill=255)
    fuse, fd = mask((HI, HI))
    fd.line((66, 46, 72, 34, 80, 30), fill=255, width=5, joint="curve")
    paint(img, dilate(union(m, fuse), 5), PAL["ink"])
    paint(img, fuse, PAL["fuse"])
    paint(img, m, PAL["bomb"])
    hl, hd = mask((HI, HI))
    hd.ellipse((36, 54, 50, 66), fill=255)
    paint(img, hl, PAL["white"], 200)
    draw_spark(HI, 82, 29, 9, img)
    # plus sign
    plus, pd = mask((HI, HI))
    pd.rounded_rectangle((80, 66, 90, 102), radius=3, fill=255)
    pd.rounded_rectangle((67, 79, 103, 89), radius=3, fill=255)
    icon_layer(img, plus, PAL["white"])
    return down(img)


def flame_mask(cx, cy, s):
    m, d = mask((HI, HI))
    pts = []
    for i in range(0, 361, 6):
        t = math.radians(i)
        # teardrop with a flickering top
        x = math.sin(t) * (1 - 0.15 * math.cos(t))
        y = -math.cos(t)
        if y < 0:  # top half pointier
            x *= (1 + y * 0.55)
            y *= 1.55
        pts.append((cx + x * s, cy + y * s))
    d.polygon(pts, fill=255)
    return m


def rounded(m, r):
    """Round off the corners of a flat mask."""
    return soft(m, r).point(lambda v: 255 if v >= 128 else 0)


def burst_points(cx, cy, radii, rot=0.0):
    n = len(radii)
    return [(cx + r * math.cos(math.pi * 2 * i / n + rot - math.pi / 2),
             cy + r * math.sin(math.pi * 2 * i / n + rot - math.pi / 2)) for i, r in enumerate(radii)]


def draw_powerup_flame():
    """Bigger blasts: a spiky cartoon explosion burst."""
    img = badge(PAL["badge_flame"])
    outer_r = [48, 25, 42, 24, 47, 26, 40, 24, 46, 25, 43, 23, 47, 26, 41, 24]
    outer, od = mask((HI, HI))
    od.polygon(burst_points(64, 66, outer_r), fill=255)
    outer = rounded(outer, 1.5)
    paint(img, dilate(outer, 5), PAL["ink"])
    paint(img, outer, PAL["spark_out"])
    mid, md = mask((HI, HI))
    md.polygon(burst_points(64, 66, [r * 0.66 for r in outer_r]), fill=255)
    paint(img, rounded(mid, 1.5), PAL["spark"])
    core, cd = mask((HI, HI))
    cd.polygon(burst_points(64, 66, [r * 0.36 for r in outer_r]), fill=255)
    paint(img, soft(rounded(core, 2), 1.5), PAL["spark_core"])
    d = ImageDraw.Draw(img)
    d.ellipse((58, 60, 70, 72), fill=rgba(PAL["white"]))
    return down(img)


def draw_powerup_speed():
    """Faster walk: a sporty running boot with speed lines."""
    img = badge(PAL["badge_speed"])
    red, red_l, red_d = PLAYERS["red"]
    upper, ud = mask((HI, HI))
    ud.polygon([(44, 28), (70, 28), (72, 50), (90, 58), (106, 66), (112, 78), (112, 86), (42, 86)], fill=255)
    upper = rounded(upper, 4)
    sole, sd = mask((HI, HI))
    sd.rounded_rectangle((38, 80, 114, 96), radius=8, fill=255)
    collar, cd = mask((HI, HI))
    cd.rounded_rectangle((40, 22, 74, 36), radius=7, fill=255)
    paint(img, dilate(union(union(upper, sole), collar), 5), PAL["ink"])
    paint(img, upper, red)
    top_highlight(img, upper, red_l, 8, alpha=170, blur=2)
    # toe cap
    toe, td = mask((HI, HI))
    td.ellipse((88, 60, 122, 92), fill=255)
    paint(img, inter(toe, upper), red_l, 150)
    # stripe on the side
    stripe, std = mask((HI, HI))
    std.line((48, 70, 64, 60, 84, 72, 100, 72), fill=255, width=7, joint="curve")
    paint(img, inter(stripe, upper), PAL["white"])
    # laces
    d = ImageDraw.Draw(img)
    for (x0, y0) in ((70, 44), (78, 52), (86, 59)):
        d.line((x0 - 6, y0 + 4, x0 + 5, y0 - 3), fill=rgba(PAL["white"]), width=4)
    # sole and collar
    paint(img, dilate(sole, 2), PAL["ink"])
    paint(img, sole, PAL["cream"])
    bottom_shade(img, sole, PAL["smoke_dark"], 5, alpha=200, blur=1)
    paint(img, dilate(collar, 2), PAL["ink"])
    paint(img, collar, PAL["white"])
    d.ellipse((48, 25, 66, 33), fill=rgba(red_d))
    # speed lines
    for (y, x0, x1) in ((44, 18, 36), (60, 16, 34), (76, 18, 34)):
        d.line((x0, y, x1, y), fill=rgba(PAL["white"]), width=5)
        d.ellipse((x0 - 2.5, y - 2.5, x0 + 2.5, y + 2.5), fill=rgba(PAL["white"]))
        d.ellipse((x1 - 2.5, y - 2.5, x1 + 2.5, y + 2.5), fill=rgba(PAL["white"]))
    return down(img)


def draw_powerup_glove():
    """Push bombs: a big red cartoon boxing glove punching right."""
    img = badge(PAL["badge_glove"])
    red, red_l, red_d = "#E8302E", "#FF7A6E", "#A51E2A"
    fist, fd = mask((HI, HI))
    fd.ellipse((38, 22, 110, 86), fill=255)
    fd.rounded_rectangle((36, 44, 70, 96), radius=16, fill=255)
    thumb, thd = mask((HI, HI))
    thd.ellipse((58, 62, 108, 94), fill=255)
    cuff, cd = mask((HI, HI))
    cd.rounded_rectangle((16, 50, 46, 98), radius=9, fill=255)
    glove = union(fist, thumb)
    paint(img, dilate(union(glove, cuff), 5), PAL["ink"])
    paint(img, cuff, PAL["cream"])
    bottom_shade(img, cuff, PAL["smoke_dark"], 6, alpha=200, blur=1)
    band, bd = mask((HI, HI))
    bd.rectangle((25, 40, 32, 104), fill=255)
    paint(img, inter(band, cuff), red)
    paint(img, glove, red)
    top_highlight(img, fist, red_l, 10, alpha=170, blur=2)
    bottom_shade(img, glove, red_d, 8, alpha=180, blur=2)
    # crease between the thumb and the fist
    d = ImageDraw.Draw(img)
    d.arc((58, 62, 108, 94), 200, 300, fill=rgba(PAL["ink"]), width=4)
    # knuckle line and glossy shine
    d.arc((60, 30, 112, 74), 300, 20, fill=rgba(red_d), width=3)
    hl, hd = mask((HI, HI))
    hd.ellipse((54, 30, 80, 44), fill=255)
    paint(img, soft(hl, 2), PAL["white"], 210)
    return down(img)


def draw_powerup_skate():
    """Skateboard, side view: thick deck with kicked-up tails, tilted as if riding."""
    img = badge(PAL["badge_skate"])
    lay = new()
    blue, blue_l, blue_d = PLAYERS["blue"]
    deck, dd = mask((HI, HI))
    dd.line((20, 50, 32, 60, 96, 60, 108, 50), fill=255, width=16, joint="curve")
    for (x, y) in ((20, 50), (108, 50)):
        dd.ellipse((x - 8, y - 8, x + 8, y + 8), fill=255)
    parts, pd = mask((HI, HI))
    for x in (42, 86):
        pd.rectangle((x - 3, 64, x + 3, 76), fill=255)
    wheels, wd = mask((HI, HI))
    for x in (42, 86):
        wd.ellipse((x - 9, 70, x + 9, 88), fill=255)
    paint(lay, dilate(union(union(deck, parts), wheels), 5), PAL["ink"])
    paint(lay, parts, PAL["stone_light"])
    paint(lay, dilate(wheels, 2), PAL["ink"])
    paint(lay, wheels, PAL["spark_out"])
    top_highlight(lay, wheels, PAL["spark"], 6, alpha=255, blur=1)
    paint(lay, deck, blue)
    top_highlight(lay, deck, blue_l, 6, alpha=220, blur=1)
    bottom_shade(lay, deck, blue_d, 5, alpha=200, blur=1)
    # grip tape on top
    grip = minus(deck, shift(deck, 0, 4))
    paint(lay, grip, PAL["ink"], 230)
    lay = lay.rotate(12, resample=Image.BICUBIC, center=(64, 66))
    img.alpha_composite(lay, (0, 4))
    # motion lines behind the board
    d = ImageDraw.Draw(img)
    for (y, x0, x1) in ((88, 18, 34), (100, 24, 42)):
        d.line((x0, y, x1, y), fill=rgba(PAL["white"]), width=5)
    return down(img)


# --------------------------------------------------------------------------
# Explosion sheet: 7 frames x 5 pieces, generated so pieces join seamlessly.
# --------------------------------------------------------------------------
# Rows (horizontal reference, tip of the arm end points right):
#   0 centre cross (L R U D), 1 middle arm (L R), 2 arm end (L), 3 T (L R D), 4 corner (L D)
EXP_CENTER, EXP_MIDDLE, EXP_END, EXP_T, EXP_CORNER = range(5)
EXP_OPEN = {EXP_CENTER: "LRUD", EXP_MIDDLE: "LR", EXP_END: "L", EXP_T: "LRD", EXP_CORNER: "LD"}
EXP_W = 3 * HI          # each piece is drawn in the middle of a 3x3 canvas
EXP_C = EXP_W // 2      # canvas centre = cell centre
FIRE_RAMP = ["#FFFFFF", "#FFF3A6", "#FFD23D", "#FF9A1F", "#F0502A", "#B8282C", "#7A2230", "#4E2A30"]
# per frame: arm half-width (hi-res), puff pulse (0/1), heat shift (+ = darker), alpha, smoke amount
EXP_FRAMES = [
    (17, 0, -1.2, 255, 0.0),
    (36, 0, -0.3, 255, 0.0),
    (41, 1, 0.0, 255, 0.0),
    (38, 0, 0.15, 255, 0.0),
    (31, 1, 0.6, 255, 0.15),
    (22, 0, 1.2, 235, 0.45),
    (13, 1, 1.9, 170, 0.75),
]


def lerp_col(a, b, t):
    a, b = rgba(a), rgba(b)
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3)) + (255,)


def fire_col(i):
    i = max(0.0, min(len(FIRE_RAMP) - 1.0, i))
    lo = int(i)
    hi = min(lo + 1, len(FIRE_RAMP) - 1)
    return lerp_col(FIRE_RAMP[lo], FIRE_RAMP[hi], i - lo)


def erode_round(m, depth):
    """Round erosion: blur then threshold (corners get rounder, not square)."""
    if depth <= 0:
        return m
    return m.filter(ImageFilter.GaussianBlur(depth / 2)).point(lambda v: 255 if v >= 250 else 0)


def exp_disc(d, dx, dy, r):
    c = EXP_C
    d.ellipse((c + dx - r, c + dy - r, c + dx + r, c + dy + r), fill=255)


def exp_half_arm(h, phase):
    """Arm from the cell centre to the right canvas edge, bubbly puffs on both edges.

    The puff pattern repeats every 64 hi-res px from the centre, so every cell
    of a straight arm is identical and the arm is symmetric under 90 deg turns.
    """
    m, d = mask((EXP_W, EXP_W))
    c = EXP_C
    d.rectangle((c, c - h, EXP_W, c + h - 1), fill=255)
    for k in range(0, 7):
        # big puffs half-way between seams, small ones on the centre and the seams
        # (keeps the cell corners clear so two seams never fight over them)
        r = h * ((0.42 + 0.05 * phase) if k % 2 else 0.26)
        for dy in (-h * 0.86, h * 0.86):
            exp_disc(d, k * 32, dy, r)
    return union(m, m.transpose(Image.FLIP_TOP_BOTTOM))


def exp_mask(row, h, phase):
    right = exp_half_arm(h, phase)
    arms = {"R": right, "L": right.transpose(Image.ROTATE_180),
            "U": right.transpose(Image.ROTATE_90), "D": right.transpose(Image.ROTATE_270)}
    m = Image.new("L", (EXP_W, EXP_W), 0)
    for side in EXP_OPEN[row]:
        m = union(m, arms[side])
    extra, d = mask((EXP_W, EXP_W))
    if row == EXP_CENTER:
        exp_disc(d, 0, 0, 1.25 * h)
        for sx in (-1, 1):
            for sy in (-1, 1):
                exp_disc(d, sx * 0.8 * h, sy * 0.8 * h, 0.42 * h)
    elif row == EXP_END:
        # rounded, bubbly tip pointing right (stays inside the cell)
        d.ellipse((EXP_C - h, EXP_C - h, EXP_C + 1.2 * h, EXP_C + h), fill=255)
        for sy in (-1, 1):
            exp_disc(d, 0.62 * h, sy * 0.55 * h, 0.5 * h)
    elif row == EXP_T:
        exp_disc(d, 0, 0, 1.1 * h)
        for sx in (-1, 1):
            exp_disc(d, sx * 0.78 * h, 0.78 * h, 0.4 * h)
    elif row == EXP_CORNER:
        exp_disc(d, 0, 0, h)
        exp_disc(d, 0.5 * h, -0.5 * h, 0.62 * h)
        exp_disc(d, -0.78 * h, 0.78 * h, 0.4 * h)
    return union(m, extra)


def exp_render(m, h, heat, alpha, smoke):
    img = new(EXP_W, EXP_W)
    ink = lerp_col(PAL["fire_ink"], "#3E3640", smoke)
    paint(img, dilate(m, OUTLINE), ink)
    # layers from the edge inward: red, orange, yellow, cream, white
    for k, depth in enumerate((0, 0.24, 0.48, 0.74, 1.0)):
        col = fire_col(4 - k + heat * 1.6)
        col = lerp_col(col, PAL["smoke_dark"], smoke * (0.7 - 0.15 * k))
        layer = m if depth == 0 else inter(soft(erode_round(m, depth * h), 2.5), m)
        paint(img, layer, col)
    if alpha < 255:
        a = img.getchannel("A").point(lambda v: v * alpha // 255)
        img.putalpha(a)
    return img


def exp_blend_edges(piece, arm, open_sides, solid=4, band=6):
    """Make each open side identical to the plain arm (solid px, then a `band` px fade)."""
    for side in open_sides:
        ref = arm if side in "LR" else arm.transpose(Image.ROTATE_90)
        g = Image.new("L", (HI, HI), 0)
        gd = ImageDraw.Draw(g)
        for i in range(solid + band):
            v = 255 if i < solid else int(255 * (1 - (i - solid) / band) ** 1.5)
            if side == "R":
                gd.line((HI - 1 - i, 0, HI - 1 - i, HI), fill=v)
            elif side == "L":
                gd.line((i, 0, i, HI), fill=v)
            elif side == "D":
                gd.line((0, HI - 1 - i, HI, HI - 1 - i), fill=v)
            else:
                gd.line((0, i, HI, i), fill=v)
        piece = Image.composite(ref, piece, g)
    return piece


def draw_explosion_sheet():
    sheet = Image.new("RGBA", (CELL * 7, CELL * 5), (0, 0, 0, 0))
    box = (HI, HI, 2 * HI, 2 * HI)
    for f, (h, phase, heat, alpha, smoke) in enumerate(EXP_FRAMES):
        arm = exp_render(exp_mask(EXP_MIDDLE, h, phase), h, heat, alpha, smoke).crop(box)
        for row in range(5):
            if row == EXP_MIDDLE:
                piece = arm
            else:
                piece = exp_render(exp_mask(row, h, phase), h, heat, alpha, smoke).crop(box)
                piece = exp_blend_edges(piece, arm, EXP_OPEN[row])
            sheet.alpha_composite(down(piece), (f * CELL, row * CELL))
    return sheet


# --------------------------------------------------------------------------
# Logo, menu background, app icon
# --------------------------------------------------------------------------
def draw_logo():
    W, H = 600 * S, 220 * S
    img = new(W, H)
    # leave room on the left for a mascot
    text = "BOOM BRICK"
    left = 150 * S
    size = 120 * S
    while True:
        font = ImageFont.truetype(str(LOGO_FONT), size)
        bb = font.getbbox(text)
        if bb[2] - bb[0] <= W - left - 24 * S:
            break
        size -= 2
    tw, th = bb[2] - bb[0], bb[3] - bb[1]
    x = left + (W - left - 16 * S - tw) // 2 - bb[0]
    y = (H - th) // 2 - bb[1] + 6 * S
    tm = Image.new("L", (W, H), 0)
    ImageDraw.Draw(tm).text((x, y), text, font=font, fill=255)

    # shadow, thick outline, gradient fill, highlight
    paint(img, shift(dilate(tm, 7 * S), 0, 7 * S), PAL["ink"], 120)
    paint(img, dilate(tm, 7 * S), PAL["ink"])
    grad = Image.new("RGBA", (W, H))
    top = rgba(PAL["spark"])
    bot = rgba(PAL["spark_out"])
    gd = ImageDraw.Draw(grad)
    y0, y1 = y + bb[1], y + bb[3]
    for yy in range(H):
        t = min(1, max(0, (yy - y0) / max(1, (y1 - y0))))
        gd.line((0, yy, W, yy), fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,))
    grad.putalpha(tm)
    img.alpha_composite(grad)
    band = minus(tm, shift(tm, 0, 6 * S))
    paint(img, band, PAL["cream"], 200)
    bottom_shade(img, tm, "#C2410C", 5 * S, alpha=170, blur=S)

    # mascot on the left, tilted
    sq = draw_monkey("red", "down", sz=156 * S, head_only=True)
    sq = sq.rotate(8, resample=Image.BICUBIC, expand=False)
    img.alpha_composite(sq, (2 * S, 28 * S))
    return down(img, (600, 220))


def hills_polygon(W, H, base, amp, freq, phase, seed):
    rnd = random.Random(seed)
    k2, p2 = rnd.uniform(1.8, 2.6), rnd.uniform(0, 6)
    pts = [(0, H)]
    for x in range(0, W + 1, 8):
        t = x / W
        y = base + amp * math.sin(t * freq * math.pi * 2 + phase) + amp * 0.4 * math.sin(t * freq * k2 * math.pi * 2 + p2)
        pts.append((x, y))
    pts.append((W, H))
    return pts


def leaf(draw, x, y, length, width, angle, fill, vein):
    a = math.radians(angle)
    ca, sa = math.cos(a), math.sin(a)
    pts = []
    for i in range(0, 21):
        t = i / 20
        pts.append((t * length, width * math.sin(t * math.pi) * (1 - 0.3 * t)))
    for i in range(20, -1, -1):
        t = i / 20
        pts.append((t * length, -width * math.sin(t * math.pi) * (1 - 0.3 * t)))
    rot = [(x + px * ca - py * sa, y + px * sa + py * ca) for (px, py) in pts]
    draw.polygon(rot, fill=fill)
    draw.line((x, y, x + length * 0.85 * ca, y + length * 0.85 * sa), fill=vein, width=max(2, int(width * 0.12)))


def draw_menu_background():
    W, H = 1152 * S, 648 * S
    img = Image.new("RGBA", (W, H))
    d = ImageDraw.Draw(img)
    a, b = rgba(PAL["sky_top"]), rgba(PAL["sky_bottom"])
    for y in range(H):
        t = y / H
        d.line((0, y, W, y), fill=tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,))
    # sun glow
    glow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glow).ellipse((W * 0.62, H * 0.08, W * 0.82, H * 0.08 + W * 0.2), fill=255)
    paint(img, glow.filter(ImageFilter.GaussianBlur(60 * S)), "#FFFBE0", 200)
    sun = Image.new("L", (W, H), 0)
    ImageDraw.Draw(sun).ellipse((W * 0.69, H * 0.16, W * 0.75, H * 0.16 + W * 0.06), fill=255)
    paint(img, sun, "#FFF5C2", 230)
    # clouds
    cl = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cl)
    for (cx, cy, s) in ((0.18, 0.16, 1.0), (0.45, 0.10, 0.7), (0.88, 0.30, 0.8)):
        cx, cy = cx * W, cy * H
        r = 40 * S * s
        for (ox, oy, rr) in ((-1.4, 0.3, 0.8), (0, 0, 1.1), (1.3, 0.25, 0.85), (0.6, 0.45, 0.8), (-0.6, 0.45, 0.8)):
            cd.ellipse((cx + ox * r - rr * r, cy + oy * r - rr * r, cx + ox * r + rr * r, cy + oy * r + rr * r), fill=255)
    paint(img, cl, "#FFFFFF", 210)

    # layered hills; each layer gets a row of round tree crowns poking out behind it
    layers = [
        (H * 0.58, 26 * S, 1.3, 0.4, PAL["hill_far"], 30),
        (H * 0.70, 30 * S, 1.8, 2.1, PAL["hill_mid"], 22),
        (H * 0.84, 22 * S, 2.4, 4.0, PAL["hill_near"], 0),
    ]
    rnd = random.Random(3)
    for i, (base, amp, freq, ph, col, crowns) in enumerate(layers):
        poly = hills_polygon(W, H, base, amp, freq, ph, i)
        crown_col = rgba(shade(col, 0.9))
        for _ in range(crowns):
            x = rnd.uniform(0, W)
            # y of the hill line at x
            hy = min(poly[1:-1], key=lambda p: abs(p[0] - x))[1]
            r = rnd.uniform(16, 30) * S * (1.3 if i else 1.0)
            y = hy + rnd.uniform(0, 10) * S
            d.ellipse((x - r, y - r, x + r, y + r), fill=crown_col)
        d.polygon(poly, fill=rgba(col))

    # jungle foliage framing the left and right edges
    dark = rgba(PAL["jungle_dark"])
    leafc = rgba(PAL["leaf"])
    leafl = rgba(PAL["leaf_light"])
    vein = rgba(shade(PAL["jungle_dark"], 0.85))
    for side in (0, 1):
        x0 = 0 if side == 0 else W
        sgn = 1 if side == 0 else -1
        for i in range(9):
            y = H * (0.05 + i * 0.12) + rnd.uniform(-20, 20) * S
            ang = (rnd.uniform(-35, 25) if side == 0 else 180 + rnd.uniform(-25, 35))
            L = rnd.uniform(150, 230) * S
            leaf(d, x0 - sgn * 30 * S, y, L, L * 0.28, ang, dark if i % 2 else leafc, vein)
        for i in range(6):
            y = H * (0.1 + i * 0.16) + rnd.uniform(-20, 20) * S
            ang = (rnd.uniform(-20, 30) if side == 0 else 180 + rnd.uniform(-30, 20))
            L = rnd.uniform(110, 160) * S
            leaf(d, x0 - sgn * 10 * S, y, L, L * 0.26, ang, leafl, vein)
    # hanging vines from the top
    for vx in (0.14, 0.27, 0.78, 0.9):
        x = vx * W
        length = rnd.uniform(0.18, 0.34) * H
        pts = [(x + 10 * S * math.sin(t / 30), t) for t in range(0, int(length), 6)]
        d.line(pts, fill=dark, width=6 * S, joint="curve")
        for j, (px, py) in enumerate(pts[10::14]):
            ang = 30 if j % 2 else 150
            leaf(d, px, py, 34 * S, 11 * S, ang, leafc, vein)
        ex, ey = pts[-1]
        leaf(d, ex, ey, 40 * S, 13 * S, 80, leafl, vein)
    # canopy along the top edge
    for i in range(16):
        x = i / 15 * W + rnd.uniform(-30, 30) * S
        r = rnd.uniform(40, 70) * S
        d.ellipse((x - r, -r * 1.1, x + r, r * 0.55), fill=dark)
    for i in range(14):
        x = (i + 0.5) / 14 * W + rnd.uniform(-30, 30) * S
        leaf(d, x, 0, rnd.uniform(60, 90) * S, 20 * S, 90 + rnd.uniform(-25, 25), leafc, vein)
    return down(img, (1152, 648))


def draw_app_icon():
    SZ = 256 * S
    img = new(SZ, SZ)
    m, md = mask((SZ, SZ))
    md.rounded_rectangle((8 * S, 8 * S, SZ - 8 * S, SZ - 8 * S), radius=56 * S, fill=255)
    paint(img, dilate(m, 5 * S), PAL["ink"])
    # jungle green radial-ish background
    bg = Image.new("RGBA", (SZ, SZ), rgba(PAL["hill_near"]))
    glow = Image.new("L", (SZ, SZ), 0)
    ImageDraw.Draw(glow).ellipse((40 * S, 30 * S, 216 * S, 206 * S), fill=255)
    paint(bg, glow.filter(ImageFilter.GaussianBlur(30 * S)), PAL["moss_light"], 255)
    bd = ImageDraw.Draw(bg)
    rnd = random.Random(11)
    vein = rgba(shade(PAL["jungle_dark"], 0.85))
    for (x, y, ang) in ((0, 30, 20), (0, 200, -30), (256, 50, 160), (256, 220, 200), (40, 256, -70), (220, 256, -110)):
        leaf(bd, x * S, y * S, 90 * S, 28 * S, ang, rgba(PAL["jungle_dark"]), vein)
    bg.putalpha(m)
    img.alpha_composite(bg)
    # gloss on the top half
    gl, gd = mask((SZ, SZ))
    gd.rounded_rectangle((20 * S, 16 * S, SZ - 20 * S, 110 * S), radius=44 * S, fill=255)
    paint(img, inter(soft(gl, 6 * S), m), "#FFFFFF", 40)
    sq = draw_monkey("red", "down", sz=240 * S, head_only=True)
    img.alpha_composite(sq, (int(8 * S), int(6 * S)))
    return down(img, (256, 256))


# --------------------------------------------------------------------------
# Copies: fonts
# --------------------------------------------------------------------------
def copy_assets():
    OUT.mkdir(parents=True, exist_ok=True)
    lg = FONTS_OUT / "luckiest_guy"
    po = FONTS_OUT / "passion_one"
    lg.mkdir(parents=True, exist_ok=True)
    po.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SRC_FONTS / "Luckiest_Guy" / "LuckiestGuy-Regular.ttf", lg / "luckiest_guy_regular.ttf")
    shutil.copyfile(SRC_FONTS / "Luckiest_Guy" / "LICENSE.txt", lg / "LICENSE.txt")
    shutil.copyfile(SRC_FONTS / "Passion_One" / "PassionOne-Regular.ttf", po / "passion_one_regular.ttf")
    shutil.copyfile(SRC_FONTS / "Passion_One" / "PassionOne-Bold.ttf", po / "passion_one_bold.ttf")
    shutil.copyfile(SRC_FONTS / "Passion_One" / "OFL.txt", po / "OFL.txt")


# --------------------------------------------------------------------------
# Previews
# --------------------------------------------------------------------------
# Explosion pieces: rotating a piece CCW by 90 deg maps its open sides L->D->R->U->L.
_CCW = {"L": "D", "D": "R", "R": "U", "U": "L"}
_STEP = {"L": (-1, 0), "R": (1, 0), "U": (0, -1), "D": (0, 1)}


def exp_piece(sheet, row, frame, rot=0):
    tile = sheet.crop((frame * CELL, row * CELL, frame * CELL + CELL, row * CELL + CELL))
    return tile.rotate(rot, expand=False) if rot else tile


def exp_pick(sides):
    """Sheet row and CCW rotation (deg) for a cell whose flame links to `sides`."""
    want = set(sides)
    for row, base in EXP_OPEN.items():
        cur = set(base)
        for rot in (0, 90, 180, 270):
            if cur == want:
                return row, rot
            cur = {_CCW[s] for s in cur}
    raise ValueError(sides)


def blast_links(blasts):
    """{cell: set of linked sides} for a list of (cx, cy, range) blasts."""
    links = {}
    for (cx, cy, rng) in blasts:
        links.setdefault((cx, cy), set())
        for side, (dx, dy) in _STEP.items():
            back = {"L": "R", "R": "L", "U": "D", "D": "U"}[side]
            prev = (cx, cy)
            for i in range(1, rng + 1):
                cell = (cx + dx * i, cy + dy * i)
                links[prev].add(side)
                links.setdefault(cell, set()).add(back)
                prev = cell
    return links


def build_arena():
    cols, rows = 13, 11
    img = Image.new("RGBA", (cols * CELL, rows * CELL))
    t = {n: Image.open(OUT / f"{n}.png").convert("RGBA") for n in
         ("floor", "floor_alt", "wall", "border", "brick", "bomb", "powerup_bomb",
          "powerup_flame", "powerup_speed", "powerup_glove", "powerup_skate",
          "player_dead", "bomb_spark")}
    sheet = Image.open(OUT / "explosion.png").convert("RGBA")
    players = {c: Image.open(OUT / f"player_{c}.png").convert("RGBA") for c in PLAYERS}
    # two blasts: (5,5) range 3 and (7,7) range 2 -> crossings, T-junctions and ends
    links = blast_links([(5, 5, 3), (7, 7, 2)])
    items = {(9, 3): "powerup_flame", (3, 1): "powerup_speed", (1, 3): "powerup_bomb",
             (9, 1): "powerup_glove", (11, 3): "powerup_skate"}
    reserved = set(links) | set(items) | {(3, 9)}

    def put(im, cx, cy):
        img.alpha_composite(im, (cx * CELL, cy * CELL))

    rnd = random.Random(5)
    for y in range(rows):
        for x in range(cols):
            put(t["floor"] if (x + y) % 2 == 0 else t["floor_alt"], x, y)
            if x in (0, cols - 1) or y in (0, rows - 1):
                put(t["border"], x, y)
            elif x % 2 == 0 and y % 2 == 0:
                put(t["wall"], x, y)
            else:
                safe = (x + y <= 2) or (x + (rows - 1 - y) <= 3) or ((cols - 1 - x) + y <= 3) or \
                       ((cols - 1 - x) + (rows - 1 - y) <= 3)
                if not safe and (x, y) not in reserved and rnd.random() < 0.55:
                    put(t["brick"], x, y)

    def frame(sheet_img, i):
        return sheet_img.crop((i * CELL, 0, i * CELL + CELL, CELL))

    put(frame(players["red"], 0), 1, 1)
    put(frame(players["blue"], 3), 11, 1)
    put(frame(players["green"], 2), 1, 9)
    put(frame(players["yellow"], 1), 11, 9)
    put(t["bomb"], 3, 9)
    for (x, y), name in items.items():
        put(t[name], x, y)
    f = 2   # peak frame
    for (x, y), sides in links.items():
        row, rot = exp_pick(sides)
        put(exp_piece(sheet, row, f, rot), x, y)
    return img.convert("RGB")


def build_previews():
    names = ["floor", "floor_alt", "wall", "border", "brick", "bomb", "bomb_spark",
             "player_red", "player_blue", "player_green", "player_yellow", "player_dead",
             "powerup_bomb", "powerup_flame", "powerup_speed", "powerup_glove", "powerup_skate",
             "explosion", "app_icon", "logo"]
    files = [str(OUT / f"{n}.png") for n in names]
    try:
        subprocess.run(["magick", "montage", "-label", "%t", "-pointsize", "14", *files,
                        "-background", "#7F7F7F", "-geometry", "+12+12", "-tile", "6x", str(ART / "preview_contact.png")], check=True)
    except (FileNotFoundError, subprocess.CalledProcessError) as e:
        print("contact sheet skipped:", e)
    build_arena().save(ART / "preview_arena.png")


# --------------------------------------------------------------------------
def main():
    copy_assets()
    save(draw_floor(PAL["grass"], 1), "floor.png")
    save(draw_floor(PAL["grass_alt"], 2), "floor_alt.png")
    save(draw_wall(), "wall.png")
    save(draw_wall(dark=True), "border.png")
    save(draw_brick(), "brick.png")
    save(draw_bomb(), "bomb.png")
    save(down(draw_spark(48, 24, 24, 22), (24, 24)), "bomb_spark.png")
    for c in PLAYERS:
        save(draw_player_sheet(c), f"player_{c}.png")
    save(draw_dead(), "player_dead.png")
    save(draw_powerup_bomb(), "powerup_bomb.png")
    save(draw_powerup_flame(), "powerup_flame.png")
    save(draw_powerup_speed(), "powerup_speed.png")
    save(draw_powerup_glove(), "powerup_glove.png")
    save(draw_powerup_skate(), "powerup_skate.png")
    save(draw_explosion_sheet(), "explosion.png")
    save(draw_logo(), "logo.png")
    save(draw_menu_background(), "menu_background.png")
    icon = draw_app_icon()
    save(icon, "app_icon.png")
    icon.save(ROOT / "game" / "icon.png", optimize=True)
    if "--no-preview" not in sys.argv:
        build_previews()
    print("done:", OUT)


if __name__ == "__main__":
    main()
