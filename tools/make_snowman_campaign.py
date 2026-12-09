# Placeholder campaign icon for the winter (Kangeiko) campaign: a snowman with a red
# tenugui scarf and a shinai, in falling snow. 32×32 pixel art scaled ×4 to 128×128,
# like the sakura icon. Writes SnowmanCampaign400_1…5 (idle, snow falling) and
# SnowmanEnter400_1…3 (tap: a hop) to the asset catalog, plus SnowGrow0…3_1…5: the snow
# building up toward the snowman (dusting, mound, ball, body + head) before the campaign.
# Usage (repo root): /usr/local/bin/python3 tools/make_snowman_campaign.py
# To use real art instead: draw art/SnowmanCampaign400_N.png / art/SnowmanEnter400_N.png
# at 128×128 and run tools/import_art.swift (it overwrites these).
import os, json
from PIL import Image

ASSETS = 'dojogo/Assets.xcassets'
SNOW = (244, 248, 255, 255); SHADE = (201, 214, 232, 255); DEEP = (168, 184, 208, 255)
COAL = (40, 40, 48, 255); CARROT = (240, 132, 48, 255); RED = (204, 56, 58, 255); RED2 = (160, 40, 44, 255)
SHINAI = (222, 196, 140, 255); SHINAI2 = (176, 146, 96, 255); GROUND = (226, 236, 248, 255)

def snowman(dy=0, squish=0):
    im = Image.new('RGBA', (32, 32), (0, 0, 0, 0)); p = im.load()
    def disc(cx, cy, rx, ry, shade_side=True):
        for y in range(32):
            for x in range(32):
                dx, dyy = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
                d = dx * dx + dyy * dyy
                if d <= 1:
                    c = SNOW
                    if shade_side and dx + dyy * 0.6 > 0.55: c = SHADE
                    if d > 0.86 and dyy > 0.2: c = DEEP
                    p[x, y] = c
    # ground
    for x in range(6, 27):
        for y in range(28, 30): p[x, y] = GROUND
    base = 23 + dy
    disc(16, base, 8.5 + squish, 6.5 - squish * 0.6)          # body
    disc(16, base - 10, 6, 5.5)                                # head
    # eyes, nose
    hy = base - 11
    p[14, hy] = COAL; p[18, hy] = COAL
    p[16, hy + 2] = CARROT; p[17, hy + 2] = CARROT; p[18, hy + 2] = (220, 110, 40, 255)
    # mouth
    for x in (14, 15, 17, 18): p[x, hy + 4] = COAL
    # red tenugui scarf with a tail
    sy = base - 6
    for x in range(10, 23): p[x, sy] = RED; p[x, sy + 1] = RED2 if x % 3 == 0 else RED
    for y in range(sy + 2, sy + 6): p[20, y] = RED; p[21, y] = RED2
    # buttons
    p[16, base - 2] = COAL; p[16, base + 1] = COAL
    # shinai held across, tip up to the right
    for i in range(12):
        x, y = 20 + i // 1, base - 1 - i
        if 0 <= x < 32 and 0 <= y < 32:
            p[x, y] = SHINAI if i % 3 else SHINAI2
    p[20, base - 1] = RED2; p[21, base - 2] = RED2           # tsuka wrap
    return im

def snowflakes(im, frame):
    p = im.load()
    flakes = [(3, 2), (9, 6), (27, 4), (24, 12), (5, 16), (29, 19), (12, 1), (2, 24)]
    for k, (x, y) in enumerate(flakes):
        yy = (y + frame * 2 + k) % 28
        xx = (x + (frame + k) % 2) % 32
        if p[xx, yy][3] == 0: p[xx, yy] = (255, 255, 255, 230)
    return im

def write(name, im32):
    im = im32.resize((128, 128), Image.NEAREST)
    d = os.path.join(ASSETS, name + '.imageset'); os.makedirs(d, exist_ok=True)
    f = name + '.png'; im.save(os.path.join(d, f))
    json.dump({"images": [{"filename": f, "idiom": "universal", "scale": "1x"},
                          {"idiom": "universal", "scale": "2x"}, {"idiom": "universal", "scale": "3x"}],
               "info": {"author": "xcode", "version": 1}}, open(os.path.join(d, 'Contents.json'), 'w'), indent=2)

def growth(stage):
    """Snow building up toward the snowman: 0 dusting, 1 small mound, 2 big ball, 3 body + head."""
    im = Image.new('RGBA', (32, 32), (0, 0, 0, 0)); p = im.load()
    for x in range(6, 27):
        for y in range(28, 30): p[x, y] = GROUND
    def disc(cx, cy, rx, ry):
        for y in range(32):
            for x in range(32):
                dx, dyy = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
                d = dx * dx + dyy * dyy
                if d <= 1 and y < 29:
                    p[x, y] = SHADE if dx + dyy * 0.6 > 0.55 else (DEEP if d > 0.86 and dyy > 0.2 else SNOW)
    if stage == 0:
        for x in range(8, 25):
            for y in range(27, 28): p[x, y] = SNOW
    elif stage == 1:
        disc(16, 28, 6, 3.5)
    elif stage == 2:
        disc(16, 23, 8.5, 6.5)
    elif stage == 3:
        disc(16, 23, 8.5, 6.5); disc(16, 13, 6, 5.5)
    return im

for i in range(5):
    write(f'SnowmanCampaign400_{i + 1}', snowflakes(snowman(), i))
for st in range(4):
    for i in range(5):
        write(f'SnowGrow{st}_{i + 1}', snowflakes(growth(st), i))
for i, (dy, sq) in enumerate([(1, 1), (-3, 0), (0, 0)]):
    write(f'SnowmanEnter400_{i + 1}', snowflakes(snowman(dy, sq), i))
print('wrote SnowmanCampaign400_1-5, SnowmanEnter400_1-3, SnowGrow0-3_1-5')
