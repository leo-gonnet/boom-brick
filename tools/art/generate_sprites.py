#!/usr/bin/env python3
"""Generate the Boom Brick V1 sprites.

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
EXPLOSION_SRC = ROOT / "Squib" / "images" / "explosionBombe.png"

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
# Players: Squib the firecracker
# --------------------------------------------------------------------------
def draw_squib(color, facing, sz=HI, spark=True):
    """facing: down, up, left, right. Coordinates are written for a 128 canvas."""
    body_c, light_c, dark_c = PLAYERS[color] if isinstance(color, str) else color
    k = sz / 128.0

    def P(*v):
        return tuple(x * k for x in v)

    ow = max(2, round(OUTLINE * k))
    img = new(sz, sz)

    # horizontal look offset
    look = {"down": 0, "up": 0, "left": -1, "right": 1}[facing]
    bx = look * 3  # body leans slightly in the look direction

    body, bd = mask((sz, sz))
    bd.rounded_rectangle(P(27 + bx, 32, 101 + bx, 110), radius=18 * k, fill=255)
    feet, fd = mask((sz, sz))
    if facing in ("left", "right"):
        fd.ellipse(P(40 + look * 8, 104, 64 + look * 8, 122), fill=255)
        fd.ellipse(P(64 + look * 8, 104, 88 + look * 8, 122), fill=255)
    else:
        fd.ellipse(P(34, 104, 60, 122), fill=255)
        fd.ellipse(P(68, 104, 94, 122), fill=255)
    fuse, fud = mask((sz, sz))
    fx = 64 + bx
    fud.line(P(fx, 34, fx + 2, 22, fx + 10, 12, fx + 16, 10), fill=255, width=round(6 * k), joint="curve")

    paint(img, dilate(union(union(body, feet), fuse), ow), PAL["ink"])
    paint(img, feet, shade(dark_c, 0.75))
    top_highlight(img, feet, light_c, round(4 * k), alpha=120, blur=k)
    paint(img, fuse, PAL["fuse"])
    paint(img, body, body_c)

    # stripes (diagonal white bands, lower half so the eyes stay clean)
    stripes, sd = mask((sz, sz))
    for y0 in (80, 96):
        sd.polygon([P(0, y0 + 8), P(128, y0 - 8), P(128, y0 - 1), P(0, y0 + 15)], fill=255)
    stripes = inter(stripes, body)
    paint(img, stripes, PAL["cream"])

    # cylinder shading: lit band on the left, shade on the right, top rim
    left_band, ld = mask((sz, sz))
    ld.rounded_rectangle(P(35 + bx, 44, 44 + bx, 100), radius=4 * k, fill=255)
    paint(img, inter(soft(left_band, 2 * k), body), light_c, 170)
    right_band = minus(body, shift(body, -round(12 * k), 0))
    paint(img, inter(soft(right_band, 3 * k), body), dark_c, 150)
    rim, rd = mask((sz, sz))
    rd.rounded_rectangle(P(27 + bx, 32, 101 + bx, 45), radius=9 * k, fill=255)
    paint(img, inter(rim, body), light_c, 200)
    bottom_shade(img, body, dark_c, round(8 * k), alpha=160, blur=2 * k)

    # eyes
    if facing != "up":
        if facing == "down":
            eyes = [(49, 60), (79, 60)]
            pupil_off = (0, 3)
        else:
            base = 64 + bx + look * 6
            eyes = [(base - 14, 60), (base + 14, 60)]
            pupil_off = (look * 5, 1)
        eye_m, ed = mask((sz, sz))
        for (ex, ey) in eyes:
            ed.ellipse(P(ex - 13, ey - 16, ex + 13, ey + 16), fill=255)
        paint(img, dilate(eye_m, max(1, round(2 * k))), PAL["ink"])
        paint(img, eye_m, PAL["white"])
        d = ImageDraw.Draw(img)
        for (ex, ey) in eyes:
            px, py = ex + pupil_off[0], ey + pupil_off[1]
            d.ellipse(P(px - 7, py - 9, px + 7, py + 9), fill=rgba(PAL["ink"]))
            d.ellipse(P(px - 4, py - 7, px + 1, py - 2), fill=rgba(PAL["white"]))
        if facing == "down":
            # little smile
            d.arc(P(56, 72, 72, 86), 20, 160, fill=rgba(PAL["ink"]), width=max(2, round(3 * k)))
    else:
        # back view: a small knot where the fuse enters
        d = ImageDraw.Draw(img)
        d.ellipse(P(fx - 8, 36, fx + 8, 47), fill=dark_c)

    if spark:
        draw_spark(sz, *P(fx + 17, 10), 9 * k, img)
    return img


def draw_player_sheet(color):
    sheet = Image.new("RGBA", (CELL * 4, CELL), (0, 0, 0, 0))
    for i, facing in enumerate(("down", "up", "left", "right")):
        sheet.paste(down(draw_squib(color, facing)), (i * CELL, 0))
    return sheet


def draw_dead():
    img = new()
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
    for (x, y, r) in ((104, 50, 6), (22, 52, 5), (110, 34, 4)):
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


def draw_powerup_flame():
    img = badge(PAL["badge_flame"])
    outer = flame_mask(64, 74, 32)
    # side licks
    lick, ld = mask((HI, HI))
    ld.polygon([(34, 82), (30, 56), (46, 70)], fill=255)
    ld.polygon([(94, 82), (100, 60), (84, 70)], fill=255)
    outer = union(outer, lick)
    paint(img, dilate(outer, 5), PAL["ink"])
    paint(img, outer, PAL["spark_out"])
    mid = flame_mask(64, 82, 22)
    paint(img, mid, PAL["spark"])
    core = flame_mask(64, 90, 11)
    paint(img, core, PAL["spark_core"])
    return down(img)


def draw_powerup_speed():
    img = badge(PAL["badge_speed"])
    bolt, bd = mask((HI, HI))
    bd.polygon([(72, 20), (36, 72), (60, 72), (50, 108), (92, 54), (68, 54), (82, 20)], fill=255)
    paint(img, dilate(bolt, 5), PAL["ink"])
    paint(img, bolt, PAL["spark"])
    paint(img, minus(bolt, shift(bolt, -5, 0)), PAL["spark_out"], 230)
    # motion lines
    d = ImageDraw.Draw(img)
    for (y, x0, x1) in ((44, 22, 40), (62, 18, 34), (80, 22, 36)):
        d.line((x0, y, x1, y), fill=rgba(PAL["white"]), width=5)
    return down(img)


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
    sq = draw_squib("red", "down", sz=170 * S)
    sq = sq.rotate(-12, resample=Image.BICUBIC, expand=False)
    img.alpha_composite(sq, (-4 * S, 26 * S))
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
    sq = draw_squib("red", "down", sz=230 * S)
    img.alpha_composite(sq, (int(12 * S), int(10 * S)))
    return down(img, (256, 256))


# --------------------------------------------------------------------------
# Copies: explosion sheet and fonts
# --------------------------------------------------------------------------
def copy_assets():
    OUT.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(EXPLOSION_SRC, OUT / "explosion.png")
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
# Explosion sheet layout: rows = piece type, columns = frames over time.
EXP_CENTER, EXP_MIDDLE, EXP_END = 0, 1, 2   # middle/end are drawn horizontal, tip pointing right


def exp_piece(sheet, row, frame, rot=0):
    tile = sheet.crop((frame * CELL, row * CELL, frame * CELL + CELL, row * CELL + CELL))
    return tile.rotate(rot, expand=False) if rot else tile


def build_arena():
    cols, rows = 13, 11
    img = Image.new("RGBA", (cols * CELL, rows * CELL))
    t = {n: Image.open(OUT / f"{n}.png").convert("RGBA") for n in
         ("floor", "floor_alt", "wall", "border", "brick", "bomb", "powerup_bomb",
          "powerup_flame", "powerup_speed", "player_dead", "bomb_spark")}
    sheet = Image.open(OUT / "explosion.png").convert("RGBA")
    players = {c: Image.open(OUT / f"player_{c}.png").convert("RGBA") for c in PLAYERS}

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
                safe = (x + y <= 3) or (x + (rows - 1 - y) <= 3) or ((cols - 1 - x) + y <= 3) or \
                       ((cols - 1 - x) + (rows - 1 - y) <= 3)
                busy = (y == 5 and 2 <= x <= 8) or (x == 5 and 2 <= y <= 8) or \
                       (x, y) in ((3, 7), (9, 3), (7, 7), (9, 7))
                if not safe and not busy and rnd.random() < 0.55:
                    put(t["brick"], x, y)

    def frame(sheet_img, i):
        return sheet_img.crop((i * CELL, 0, i * CELL + CELL, CELL))

    put(frame(players["red"], 0), 1, 1)
    put(frame(players["blue"], 3), 11, 1)
    put(frame(players["green"], 2), 1, 9)
    put(frame(players["yellow"], 1), 11, 9)
    put(t["bomb"], 3, 7)
    put(t["powerup_flame"], 9, 3)
    # explosion cross centred at (6,5), range 2, frame 3 (peak)
    f = 3
    cx, cy = 5, 5
    put(exp_piece(sheet, EXP_CENTER, f), cx, cy)
    for (dx, dy, rot) in ((1, 0, 0), (-1, 0, 180), (0, -1, 90), (0, 1, 270)):
        put(exp_piece(sheet, EXP_MIDDLE, f, rot), cx + dx, cy + dy)
        put(exp_piece(sheet, EXP_END, f, rot), cx + 2 * dx, cy + 2 * dy)
    put(t["powerup_speed"], 7, 7)
    put(t["powerup_bomb"], 9, 7)
    return img.convert("RGB")


def build_previews():
    tmp = ART / "_contact_tmp"
    tmp.mkdir(exist_ok=True)
    names = ["floor", "floor_alt", "wall", "border", "brick", "bomb", "bomb_spark",
             "player_red", "player_blue", "player_green", "player_yellow", "player_dead",
             "powerup_bomb", "powerup_flame", "powerup_speed", "explosion", "app_icon", "logo"]
    files = [str(OUT / f"{n}.png") for n in names]
    try:
        subprocess.run(["magick", "montage", "-label", "%t", "-pointsize", "14", *files,
                        "-background", "#7F7F7F", "-geometry", "+12+12", "-tile", "6x", str(ART / "preview_contact.png")], check=True)
    except (FileNotFoundError, subprocess.CalledProcessError) as e:
        print("contact sheet skipped:", e)
    shutil.rmtree(tmp, ignore_errors=True)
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
