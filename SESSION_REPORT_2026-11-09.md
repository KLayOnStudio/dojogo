# Session Report: November 9, 2026
## Shimenawa & Furoshiki Art, Bald Avatar Head, New Hair Styles, Non-Human Skin, Bigger Dock Rocks

---

## Summary

- **New real art:** the shimenawa item and the furoshiki (NIMOTSU) icon.
- **The avatar:**
  - It now has a **real bald head**, drawn by the user. "No hair" used to show a cut-off head with hair strands baked into the body.
  - The user's **three new hair styles** are imported.
  - It has **three non-human skin colors**.
- **The north island's dock rocks are 50% larger.**
- **References:** 32×32 avatar reference images now exist for drawing new parts.
- **Sizing rules:** we agreed on how art sizes work for NIMOTSU items, nav icons and avatar parts.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**. The user checked the avatar on device ("working pretty well") and fixed the forehead themselves.

| Commit | What |
|---|---|
| `dc58f95` | Shimenawa art (32×32), shown square everywhere |
| `7e36c4e` | Furoshiki art (32×32) at 32 pt in the nav bar and NIMOTSU header |
| `ab75b23` | Avatar reference images for aligning new parts |
| `0e8bb6d` | Rough bald-head reference (since replaced) |
| `2ab2b46` | Bald head body from the user's drawing; mint / light purple / light blue skin |
| `28ed413` | The user's new hair styles 1–3 imported |
| `700b2cd` | Dock rocks 50% larger; bald head redrawn with a smaller forehead |

---

## 1. Art Size Rules (agreed)

| Kind | Canvas | Shown at | Why |
|---|---|---|---|
| **NIMOTSU items** (shimenawa, omamori, future items) | **32×32**, item drawn as large as it needs, with transparent space around | **4/3 pt/px ≈ 43 pt** (`ItemArt.slotSize`) in the bag, bubbles and flight; **2/3 ≈ 21 pt** (`ItemArt.onDeckSize`) on the kobune deck | Same pixel size as the avatar and kobune; ~44 pt tap target; whole screen pixels on 3× displays |
| **Nav icons** (furoshiki) | 32×32 | **1 pt/px = 32 pt** | Sharp, and close to the other bar icons (~34–36 pt). 36 pt would have been blurry |
| **Avatar parts** (body, hair, face, tenugui, gi, hakama) | **32×32, never cropped** | With the avatar | The OG avatars are 32×32 too, so everything lines up pixel for pixel |
| **Dock rocks** | 80×24 | **2 pt/px** (`DockRocksArt.pointsPerPixel`), ≈160×48 pt | +50% was requested as "30–50%". 2 pt/px is the only sharp size in that range; 5/3 would be +25% |

**Sharp sizes:** an art pixel must cover a whole number of screen pixels on 3× displays. So use 1/3-pt steps: 2/3, 1, 4/3, 5/3, 2 pt per pixel.

**Bottles** keep their 17×25 art. Moving them to a 32×32 canvas would shift `BottleArt.interior`.

The art list (`docs/dojogo_art_list.xlsx`) is updated for the shimenawa and the furoshiki. The user's Status column was left alone. **Still stale:**
- the hotaru, bottle and kobune rows (old placeholder sizes)
- the dock rocks, which have no rows yet

---

## 2. Shimenawa and Furoshiki

**Shimenawa** (`art/shimenawaSprite.png`, 32×32): a coiled rope ring with white shide and frayed ends.
- Every place it's drawn now uses `ItemArt` sizes: the boat deck, the collect bubble, the landing bubble, the missing outline, the NIMOTSU slot, and both flights.
- The glow behind square keepsakes is now **round**. Wide and tall art, like the bottle, keeps its old glow shape.

**Furoshiki** (`art/furoshikiSprite.png`, 32×32): shown at 32 pt in the nav bar and the NIMOTSU header.

Both first drafts are backed up in `art/originals/`.

---

## 3. Avatar

### Bald head
- **The problem:** the old body layer (split from `kendoka2`) had **no top of the head** and **hair strands baked in** on the right. That made "no hair" look broken.
- **The fix:** the user drew a bald head with an ear, as `art/templates/avatar/reference/ref_bald_head.png`, then redrew it with a smaller forehead (the head now starts at row 3).
- **How the body is built:**
  - `art/avatarBody.png` = the user's head (rows 0–15) + the existing neck (row 16) + feet (row 30).
  - The user's off-white (255, 253, 239) is converted to **pure white** so skin tints are true.
  - The template copy in `art/templates/avatar/avatarBody.png` is kept in sync.
- **To update the head again:** the user saves over `ref_bald_head.png`, then Claude reruns the merge (head rows <16 from the reference, rows ≥16 from the current body, near-white → pure white), the import, and the reference refresh.

### Hair styles
- The user's new `art/avatarHair1–3.png` are imported, replacing the placeholders.
- They work with and without a tenugui. A tenugui covers rows 0–8, columns 9–29.
- **New styles** go in `art/avatarHair4.png` onward. They need a catalog entry: append codes, never renumber.

### Skin colors
- Codes **5–7** were appended to `AvatarCatalog` `.skin`: mint `#BDEBD2`, light purple `#D6C6F2`, light blue `#C2DEF7`.
- Saved avatars are unaffected.

### "No tenugui"
- It already existed as the **✕ swatch**, first in the TENUGUI row.

### References (`art/templates/avatar/reference/`, skipped by the importer)

| File | Use |
|---|---|
| `ref_bald_head.png` | Source of the body's head |
| `ref_base_no_hair_no_tenugui.png` | For drawing hair |
| `ref_tenugui_covers_this.png` | Red mask of the area the tenugui hides |
| `ref_default_avatar.png` | The default look |
| `ref_base_no_face.png` | For drawing eyes, brows and mouth |
| `ref_kendoka2_original.png` | The original OG avatar |

**How to draw a part:**
1. Put the reference underneath as a guide layer.
2. Draw the part on its own layer.
3. Save the part alone on its transparent 32×32 canvas.

**Colors:**
- **Tinted layers** (body, hair, gi, hakama, tenugui): the main color is **pure white**, shading is grey, and outlines are black.
- **Face parts** keep their drawn colors.

### Notes
- **Gotcha:** `swift tools/import_art.swift` imports **every** PNG at the top of `art/`. Today it imported the user's in-progress hair files alongside the furoshiki. Mention any unexpected imports to the user.
- Python with Pillow is at `/usr/local/bin/python3`. The default `python3` lacks it. openpyxl, for the art list, is in `~/opt/anaconda3/bin/python3`.

---

## 4. Next

1. **The user checks on device:**
   - the 50% larger rocks: do they overlap the pier, the kobune or the avatar? If so, nudge `WorldLayout.northDockRocks`
   - the rope landing on them (long-press NIMOTSU to reset)
   - the new forehead, with all hair styles
2. **More avatar art** as the user draws it: more hair styles (`avatarHair4+`), face parts, and maybe gi/hakama/tenugui.
3. **Art list:** update the stale rows (hotaru, bottle, kobune) and add the dock rocks.
4. **Still pending:**
   - north island GROVE/PLAZA
   - backend sync of hotaru and world state (needed before release and for Android)
   - the external shinai IMU
   - verifying custom-avatar saving on a signed-in account and in the inbox
