# Splits the Tsuba island art into an island layer and a wave layer, so the app can
# animate the waves (they lap and shimmer) while the island stays still.
#
# Usage (repo root): /usr/local/bin/python3 tools/split_island_waves.py
# Reads art/tsubashimaSprite.png (the user's art, the source of truth) and writes the
# asset catalog image sets tsubashimaBase and tsubashimaWaves (1×/2×/3×, sharp).
# Re-run after editing the island art (after tools/import_art.swift).
#
# Wave pixels: the foam / light-blue colors around the shore, outside the centre pool.
# Foam touching the land (8 neighbours) stays in the base layer, still, so the moving
# waves never open a gap at the shoreline.
import os, json
from PIL import Image

SRC = 'art/tsubashimaSprite.png'
ASSETS = 'dojogo/Assets.xcassets'
WAVE_COLORS = {(213, 242, 244), (154, 228, 213), (163, 213, 235), (202, 237, 216)}
POOL = (28, 33, 38, 55)   # x0, y0, x1, y1: the nakago-ana pool keeps its water still

def write(name, im):
    d = os.path.join(ASSETS, name + '.imageset'); os.makedirs(d, exist_ok=True)
    imgs = []
    for s in (1, 2, 3):
        f = f'{name}@{s}x.png'
        im.resize((im.width * s, im.height * s), Image.NEAREST).save(os.path.join(d, f))
        imgs.append({"filename": f, "idiom": "universal", "scale": f"{s}x"})
    json.dump({"images": imgs, "info": {"author": "xcode", "version": 1},
               "properties": {"preserves-vector-representation": False}},
              open(os.path.join(d, 'Contents.json'), 'w'), indent=2)

src = Image.open(SRC).convert('RGBA')
base, waves = src.copy(), Image.new('RGBA', src.size, (0, 0, 0, 0))
pb, pw, ps = base.load(), waves.load(), src.load()
def is_wave(x, y):
    p = ps[x, y]
    in_pool = POOL[0] <= x <= POOL[2] and POOL[1] <= y <= POOL[3]
    return p[3] > 0 and p[:3] in WAVE_COLORS and not in_pool

def is_land(x, y):
    return 0 <= x < src.width and 0 <= y < src.height and ps[x, y][3] > 0 and not is_wave(x, y)

n = kept = 0
for y in range(src.height):
    for x in range(src.width):
        if not is_wave(x, y):
            continue
        if any(is_land(x + dx, y + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
            kept += 1          # shore foam: stays still with the island
            continue
        pw[x, y] = ps[x, y]; pb[x, y] = (0, 0, 0, 0); n += 1
write('tsubashimaBase', base)
write('tsubashimaWaves', waves)
print(f'{n} moving wave pixels, {kept} shore foam pixels kept still → tsubashimaBase + tsubashimaWaves')
