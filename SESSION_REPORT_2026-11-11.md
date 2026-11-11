# Session Report: November 11, 2026
## North Island Map: Route Box Removed, Drawing Template, Tsuba Island Shape

---

## Summary

- **Sailing:** the lit "middle box" between the islands is gone. The kobune's lantern now lights a soft circle in the fog around the boat.
- **Sea:** the user decided to **keep separate ocean patterns for now**. The shared-sea plan from Nov 10 is shelved.
- **A drawing template** for the north island map is in the repo.
- **Shape:** the user picked **Tsuba island** and is drawing it.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**.

| Commit | What |
|---|---|
| `a5f3dab` | Remove the lit route box between islands; the kobune's lantern lights the fog |
| `72a0fa2` | North island map template (64×96) with placement markers |

---

## 1. Fog While Sailing

- `WorldFogView.litRects()` now lights only the home island. The route box is gone.
- A new `boatLight` parameter lights a radial pool (radius 0.32 screen widths) around the kobune:
  - while sailing, it follows the boat
  - at the north island before landing, it sits at the dock boat spot
- **The user should check on the phone:** the size of the lantern light, and whether the sea is too dark.

## 2. North Island Template (`art/templates/north_island/`)

- `north_placeholder_64x96.png`: the current placeholder.
- `north_markers_64x96.png`: where things sit now:
  - red = stages
  - orange = dock rocks
  - blue = kobune
  - purple = avatar stand
  - yellow ellipse = port light
  - light-blue line = mist
- `README.md` has the legend and the hidden areas:
  - columns 0–9 and 55–63 are cut off on iPhone
  - rows 0–19 are under the top bar
  - rows 84–95 are under the nav bar
- **Save the final art as `art/newIslandMap.png`.**

## 3. Tsuba Island: Size Guide

- **Canvas:** 64×96, the same grid as the home map. Include the sea. About 9 pt per map pixel on screen.
- **The island:** about **36–40 px** across, centered near **row 50**.
- **The ring of land:** about **10–12 px** thick, with room for gates (a gate is about 5 px), a path and trees.
- **The lagoon:** about 14–18 px across.
- **The dock:** in a gap at the south, around **rows 70–75**.
- **Shallows:** a lighter ring, both outside the island and in the lagoon, so it reads as an island and not a donut.

---

## Next

1. **The user finishes `art/newIslandMap.png`.** Then Claude:
   - runs `swift tools/import_art.swift`
   - re-tunes the `WorldLayout` north coordinates to the art: dock rocks, boat, offshore spot, mist line, avatar stand, port light, and SHORE/GROVE/PLAZA (PLAZA currently sits under the top bar)
2. **Watch out:** the user's `art/reference.png` (uncommitted) is at the top of `art/`, so the importer would import it too. Move it into `art/templates/` or skip it.
3. **Still pending:**
   - more avatar items (`avatarHair4+`, face parts)
   - update the stale art-list rows and add dock rocks
   - GROVE/PLAZA gates
   - backend sync of hotaru and world state
   - the external shinai IMU
