#!/usr/bin/env python3
"""Placeholder layers for the custom avatar (temporary art until the real sprites are drawn).

Usage: python3 tools/make_avatar_layers.py dojogo/Assets.xcassets   (needs Pillow)

Splits the OG `kendoka2` sprite (32x32 pixel art, stored at 2x) by color into
layers, and adds simple placeholder face parts and hair styles. Tinted layers
are written in greys, with the part's main color as white, so the app can
multiply them by any color (see AvatarCatalog.swift). Black outlines stay black.

Layers, bottom to top: avatarBody (skin), avatarHakama, avatarGi, avatarHands
(full color: hands + shinai), avatarEyes*, avatarBrows*, avatarMouth*,
avatarHair* (tinted by hair color), avatarTenugui (drawn over the hair).
Writes <name>.imageset folders at 1x/2x/3x (nearest neighbor), 32x32 at 1x.
"""
import glob
import json
import os
import shutil
import sys

from PIL import Image

ASSETS = sys.argv[1]
N = 32

# OG palette (kendoka2)
OUTLINE = (25, 24, 23)
SKIN = (242, 221, 200)
DARK = (34, 32, 52)          # gi/hakama outline
TENUGUI = (255, 253, 239)
TENUGUI_SHADE = (118, 120, 128)
GI = (119, 108, 217)
HAKAMA = (89, 81, 166)
HAKAMA_SHADE = (72, 63, 153)
HANDS = {(255, 213, 150), (249, 249, 230), (236, 150, 56), (217, 167, 92), (210, 208, 205),
         (236, 236, 230), (210, 210, 192), (189, 204, 181), (242, 237, 230), (249, 171, 9)}


def load_og():
    path = sorted(glob.glob(os.path.join(ASSETS, "kendoka2.imageset", "*32*.png")))[0]
    im = Image.open(path).convert("RGBA")
    step = im.size[0] // N
    px = im.load()
    return [[px[x * step, y * step] if px[x * step, y * step][3] > 0 else None
             for x in range(N)] for y in range(N)]


def lum(c):
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]


def grey(c, main):
    """A pixel as a grey relative to the layer's main color (main → white)."""
    v = min(255, round(255 * lum(c) / lum(main)))
    return (v, v, v, 255)


def empty():
    return [[None] * N for _ in range(N)]


og = load_og()

# Head region (tenugui/hair): rows 0–6, plus the knot hanging at the left (rows 7–8, x < 11)
def in_head(x, y):
    return y <= 6 or (y <= 8 and x < 11)

# Face features in the OG, at 32x32: eyes, mouth (painted over with skin in the body layer)
OG_FACE = {(15, 9), (15, 10), (18, 9), (18, 10), (16, 13), (17, 13)}

body, gi, hakama, hands, tenugui = empty(), empty(), empty(), empty(), empty()
head_shape = set()   # every pixel of the tenugui, for hair shapes
for y in range(N):
    for x in range(N):
        c = og[y][x]
        if c is None:
            continue
        rgb = c[:3]
        if in_head(x, y) and rgb in (OUTLINE, TENUGUI, TENUGUI_SHADE):
            tenugui[y][x] = grey(rgb, TENUGUI) if rgb != OUTLINE else c
            head_shape.add((x, y))
        elif rgb in HANDS:
            hands[y][x] = c
        elif rgb == SKIN:
            body[y][x] = (255, 255, 255, 255)
        elif rgb == GI:
            gi[y][x] = (255, 255, 255, 255)
        elif rgb in (HAKAMA, HAKAMA_SHADE):
            hakama[y][x] = grey(rgb, HAKAMA)
        elif rgb == OUTLINE:
            if (x, y) in OG_FACE:
                body[y][x] = (255, 255, 255, 255)      # skin under the eyes/mouth
            elif y <= 15:
                body[y][x] = c                          # face outline
            else:
                gi[y][x] = c
        elif rgb == DARK:
            (gi if y <= 22 else hakama)[y][x] = c

INK = OUTLINE + (255,)


def part(pixels):
    g = empty()
    for x, y in pixels:
        g[y][x] = INK
    return g


eyes = {
    "avatarEyes0": part({(15, 9), (15, 10), (18, 9), (18, 10)}),            # OG: tall dots
    "avatarEyes1": part({(15, 10), (18, 10)}),                              # small dots
    "avatarEyes2": part({(14, 10), (15, 10), (18, 10), (19, 10)}),          # sleepy lines
    "avatarEyes3": part({(14, 10), (15, 9), (16, 10), (17, 10), (18, 9), (19, 10)}),  # smiling ^^
}
brows = {
    # avatarBrows0 = none (no layer)
    "avatarBrows1": part({(15, 8), (18, 8)}),                               # thin
    "avatarBrows2": part({(14, 8), (15, 8), (18, 8), (19, 8)}),             # thick
    "avatarBrows3": part({(14, 7), (15, 8), (18, 8), (19, 7)}),             # angled (fierce)
}
mouths = {
    "avatarMouth0": part({(16, 13), (17, 13)}),                             # OG: flat
    "avatarMouth1": part({(15, 13), (16, 14), (17, 14), (18, 13)}),         # smile
    "avatarMouth2": part({(16, 13), (17, 13), (16, 14), (17, 14)}),         # open (kiai)
    "avatarMouth3": part({(16, 13), (17, 13), (18, 12)}),                   # smirk
}


def hair(extra):
    """The head shape filled as hair (seen when there's no tenugui), plus what shows below it."""
    g = empty()
    pixels = set(head_shape) | extra
    for x, y in pixels:
        edge = any((x + dx, y + dy) not in pixels for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        g[y][x] = INK if edge else (200, 200, 200, 255)
    return g


sides = {(x, y) for x in (11, 12) for y in range(7, 10)} | {(x, y) for x in (22, 23) for y in range(7, 9)}
hairs = {
    # avatarHair0 = shaved (no layer)
    "avatarHair1": hair(sides),                                             # short: sideburns
    "avatarHair2": hair(sides | {(x, y) for x in (10, 11, 12) for y in range(7, 15)}
                        | {(x, y) for x in (22, 23, 24) for y in range(7, 13)}),   # long
    "avatarHair3": hair(sides | {(x, y) for x in (10, 11) for y in range(5, 14)}
                        | {(x, y) for x in (9, 10) for y in range(13, 16)}),               # ponytail
}

layers = {"avatarBody": body, "avatarGi": gi, "avatarHakama": hakama, "avatarHands": hands,
          "avatarTenugui": tenugui, **eyes, **brows, **mouths, **hairs}


def write(name, grid):
    # Hand-drawn art in art/<name>.png wins: never overwrite it (see tools/import_art.swift)
    if os.path.exists(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(ASSETS))), "art", name + ".png")):
        print("skip", name, "(art exists)")
        return
    folder = os.path.join(ASSETS, name + ".imageset")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    images = []
    for s in (1, 2, 3):
        im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
        for y in range(N):
            for x in range(N):
                if grid[y][x]:
                    im.putpixel((x, y), grid[y][x])
        fname = f"{name}@{s}x.png"
        im.resize((N * s, N * s), Image.NEAREST).save(os.path.join(folder, fname))
        images.append({"filename": fname, "idiom": "universal", "scale": f"{s}x"})
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1},
                   "properties": {"preserves-vector-representation": False}}, f, indent=2)


for name, grid in layers.items():
    write(name, grid)
print(f"wrote {len(layers)} avatar layers")
