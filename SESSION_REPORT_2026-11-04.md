# Session Report: November 4, 2026
## Custom Avatars, Nudge Message Decision, Art List

---

## Summary

- **Custom avatar builder is built and working.** The user tested it on the phone: "better than I imagined".
- **Free-text nudge messages are deferred.** Nudges stay preset-only for now (see below).
- **Art list spreadsheet created**, so the user can start drawing the real pixel art: `docs/dojogo_art_list.xlsx`.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**.

| Commit | What |
|---|---|
| `693df2d` | Custom avatars: layered parts, saved as a short code |
| `c10260c` | Profile: custom avatar (EDIT) first, then the OG avatars |
| (this commit) | Session report + art list spreadsheet |

---

## 1. Custom Nudge Messages (decided: not now)

- **Backend:** `CreateNudge` already accepts free text up to 100 characters. The user is fine with 100.
- **Why it's deferred:** App Store guideline 1.2 (user-generated content) requires all of the following, and dojogo has none yet. Without them the update risks rejection.
  - a filter for objectionable text
  - report
  - block
  - contact info
- **Apple doesn't provide a text filter.** SensitiveContentAnalysis is images/video only. When this is revisited, the filter options are:
  - a backend word list
  - a moderation service: Azure AI Content Safety fits, since the backend is on Azure
  - both
- **Also needed then:** block (NAKAMA) and report (received nudge). About 2 sessions.

## 2. Custom Avatar

**User's decisions:**
- The OG avatars stay. A custom avatar is added as the **first** option in Profile, with EDIT.
- **Parts:** skin tone, eyes, brows, mouth, hair style + hair color, tenugui color (or none), gi color, hakama color.
- **Hair and tenugui together:** the tenugui is drawn over the hair, and hair shows where it doesn't cover.
- **Saved as a code, not an uploaded image,** so other phones can show it.
- **Later:** reward items (patterned tenugui, special gi/hakama colors), and eventually bogu.

**How it works:**
- **`Models/AvatarCatalog.swift`:**
  - Slots in code order. Append only: bogu slots go at the end.
  - Items have stable codes: a tinted grey sprite, or a full-color sprite. There's a `reward` field, but unlocking isn't built yet.
  - `CustomAvatar` encodes/decodes `"c1:"` + 2 base-36 chars per slot (21 chars). It fits the existing `users.avatar` VARCHAR(50), so **no backend change**.
  - An unknown item falls back to the slot's default.
- **Drawing order:** skin → hakama → gi → hands/shinai → eyes → brows → mouth → hair (hair color) → tenugui.
- **`AvatarSprite`** (in `AvatarView.swift`) draws an OG name or a custom code. It's used by AvatarView (map, boat), Profile and Inbox.
- **`Views/AvatarBuilderView.swift`:** live preview, ◀ ▶ for shapes, swatches for colors, SAVE / CANCEL.
- **Profile:** custom (EDIT) → OG 1/11 … 11/11. Existing players keep their OG avatar. An unmatched avatar falls back to OG #1.
- **Placeholder layers:** `tools/make_avatar_layers.py` (Pillow) splits the OG `kendoka2` sprite by color into grey layers, plus placeholder face parts and hair. The default custom avatar looks like the OG one.
- **Debug options:** `-customAvatar` (sample avatar on the map), `-avatarBuilder` (open the builder from the map).

**Known gap:** older app versions show a blank avatar for custom codes. This affects only people who haven't updated.

## 3. Art List (`docs/dojogo_art_list.xlsx`)

- **Placeholder images (28):** every image to draw, with:
  - pixel size and size on screen
  - a pt-per-px formula
  - grey/tinted or full color
  - constraints
  - a Status dropdown and a done count
- **Drawn in code (20):** each visual with a recommendation (keep code / image / image + code effect), the reason, and a decision dropdown.
- **Existing art:** a reference list.

**Formulas weren't verified,** because LibreOffice isn't installed. The file is set to recalculate on open.

**Size rules told to the user:**
- Display sizes are set in code, so pixel sizes are flexible. The same shape needs no change. A new shape means a one-line frame change.
- **Strict:** all avatar layers share one canvas.
- **Needs re-tuning if the art changes:** the bottle's interior (the fill is drawn in code); north island map positions (fractions of the map: gates, pier, dock, mooring, mist, port light); attach points (avatar on deck, shimenawa over the pier, candle flame).
- **Suggested:** pick one pixel scale. The placeholders are mixed: about 3, 2.25 and 1.75 pt per px.

---

## Before Pushing

- Phone checks still open from 2026-11-02:
  - SHORE hotaru progress after a real session
  - the real ✓ tap in NIMOTSU
  - the NIMOTSU glow
- **Re-running a generator script overwrites real art with placeholders.** That applies to `tools/make_sprites.swift` and `tools/make_avatar_layers.py`. Make them skip existing images before any art lands.
- Pushing to main deploys the backend live. Confirm with the user first.

## Next Steps

1. The user draws the pixel art from the spreadsheet. Hand-off: 1× PNG at the grid size, named like the image; Claude makes the 2×/3× sizes. Or replace the files in Xcode.
2. Make the generators skip existing images.
3. Turn the code-drawn pieces the user picks into images: stage candle, scroll, catch bottle, hotaru.
4. Still open: what clearing SHORE does; GROVE/PLAZA; reward unlocks; backend sync of hotaru/world/candles before release.

---

## Later on Nov 4: First Real Art, Bottle Lights, TEGAMI in NIMOTSU (`ea219fb`)

### Art pipeline
- **`art/` is the source folder** for hand-drawn pixel art. Drop in a 1× PNG named like the asset (e.g. `art/hotaruSprite.png`), then run `swift tools/import_art.swift` from the repo root. It writes the 1×/2×/3× imageset with nearest-neighbor scaling.
- **The generators now skip art.** `tools/make_sprites.swift` and `tools/make_avatar_layers.py` skip any name that has `art/<name>.png`, so re-running them is safe. This resolves the "Before Pushing" warning above.
- **Advice given:** don't resize pixel art in an editor. Blur comes from smooth scaling when drawn, so the app uses `.interpolation(.none)`.
- **Sharp display sizes** for 32-px art on 3× iPhones are multiples of 10.67 pt (21.33 / 32 / 42.67).

### Hotaru (first real art: 32×32)
- **Everywhere:** used in session, the catch scene, the flight into the bottle, NIMOTSU, and next to the bottle count, at sharp sizes. The glow is now a soft radial fade instead of a flat disc.
- **Motion:** an eased **turn-around flip** (~0.15 s) when the left/right direction changes, a **tilt** with the climb or dive (≤14°), and a quick **bank** (9°) on sudden turns. The user approved it.

### Bottle lights (`Views/World/BottleLights.swift`)
- **Filling:** one soft glow per hotaru drifts inside the glass, blinking out of step.
- **Full:** the glass fills with light and all glows pulse **in sync**. The user approved it.
- **Where:** in the NIMOTSU bottles, the boat bubble, and the catch scene. The catch-scene bottle now draws the bottle *art* (it was a code rectangle) and sizes itself from the art's pixel size.
- **Drawing:** lights are drawn additively over the art. **When the bottle art lands, re-tune only `BottleArt.interior`.**

### Navigation
- **TEGAMI moved into NIMOTSU** as the 2nd keepsake slot: lit, pulsing and badged with unread mail; greyed and disabled once everything is read.
- **The bottom bar** is NIMOTSU (carrying the unread badge) + INSIGHTS / RANKS / NAKAMA / PROFILE. Guests see NIMOTSU only.
- **Open question:** greyed TEGAMI can't be tapped, so old letters can't be re-read. Ask if it should stay tappable.

### Debug
- `-autoGuest -hotaruPreview` shows 6 hotaru, then the catch-scene look after 3 s. Add `-autoCatch` to auto-catch them into the bottle.

### Working preference
- **The user does the visual checks** on their phone. Build, then say what to look at; no simulator screenshots unless asked.

### Next
1. The user is drawing art, starting with the bottle. When it lands: import it, re-tune `BottleArt.interior`, check the catch scene.
2. Then the remaining items on the art list.
