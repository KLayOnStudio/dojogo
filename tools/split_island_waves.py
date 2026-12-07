# Splits the Tsuba island art into an island layer and a wave layer, so the app can
# animate the waves (they lap and shimmer) while the island stays still.
#
# Usage (repo root): /usr/local/bin/python3 tools/split_island_waves.py
# Reads art/tsubashimaSprite.png (the user's art, the source of truth) and writes the
# asset catalog image sets tsubashimaBase and tsubashimaWaves (1×/2×/3×, sharp).
# Re-run after editing the island art (after tools/import_art.swift).
#
# Wave pixels: the foam / light-blue colors around the shore, outside the centre pool.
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
n = 0
for y in range(src.height):
    for x in range(src.width):
        p = ps[x, y]
        in_pool = POOL[0] <= x <= POOL[2] and POOL[1] <= y <= POOL[3]
        if p[3] > 0 and p[:3] in WAVE_COLORS and not in_pool:
            pw[x, y] = p; pb[x, y] = (0, 0, 0, 0); n += 1
write('tsubashimaBase', base)
write('tsubashimaWaves', waves)
print(f'{n} wave pixels split out → tsubashimaBase + tsubashimaWaves')
