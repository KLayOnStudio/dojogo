# Session Report: November 5–6, 2026
## Real Art (Bottle, Kobune, Dock Rocks), Landing at the Dock, Kobune Lantern

---

## Summary

- **More real art is in:** the bottle, the kobune (lit and unlit), and the dock rocks (with and without the shimenawa).
- **The north island's torii are now weathered white**, recolored from the original gate in code.
- **The landing moved:** the shimenawa is now asked at the north island's dock and hangs between two rocks there.
- **The kobune's lantern is lit once with a bottle of hotaru**, which is spent. After that the boat sails freely.
- **The glow over the avatar is gone.** A one-time mark on NIMOTSU announces the first full bottle instead.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**.

---

## 1. Art Imported

Pipeline as before:
- Drawings go in `art/<name>.png`.
- `swift tools/import_art.swift` (run from the repo root) turns each one into a 1×/2×/3× imageset.
- Each first draft is backed up in `art/originals/`.

| Art | Size | Notes |
|---|---|---|
| `bottleSprite` | 17×25 (trimmed from 17×27) | Symmetric redraw. The glass interior is set to columns 2–14, rows 6–21 (`BottleArt.interior`). |
| `kobuneSprite`, `kobuneLitSprite` | 48×32 | Shown at 4/3 pt per pixel, the same pixel size as the avatar riding in it. The lantern is at the lower left, px (8.5, 22.5). |
| `dockRocks`, `dockRocksShimenawa` | 80×24 | Asymmetric rocks; the second has the rope hung. The flying shimenawa lands at px (45, 11). |
| `toriiGateNorth` | 16×16 | Generated from `toriiGate`, then recolored twice by the user's choices (see below). Editable like any art. |

### Avatar templates
- `art/templates/avatar/` holds the 19 current placeholder layers, all 32×32, as starting canvases.
- Avatar parts must stay on the full 32×32 canvas, never cropped, because their position on the grid places them on the avatar.
- The importer ignores subfolders.

### NIMOTSU alignment fix
- **The bug:** full bottles sat 5 pt lower than bottles still filling.
- **The cause:** the full bottle's 60 pt glow was part of the layout.
- **The fix:** the glow is now a background, centered on the glass.

### White torii (north island only)
- **The white body:** the gate's oranges became four shades, cool white `#F0F3F2` plus three grey / light-blue shading tones (`#D2DCE1`, `#B4C3CC`, `#93A4AF`).
- **The beam and outline:** the browns became navy, `#24345A` and `#16203A`.
- **Where it's used:** `Stage.gateSprite` picks `toriiGateNorth` for north island stages (the map and the shrine close-up). The home island keeps its orange gates.

---

## 2. The Kobune

### The avatar on board
- `KobuneArt` in `WorldViews.swift` defines the boat art's size and anchor points.
- The avatar's 32×32 canvas is centered on the boat and raised 8 px (`riderTopLeft` = (8, −8)).
- It's drawn **on top of** the boat, so the whole avatar shows.

### Lighting the lantern (first time only)
1. The kobune starts dark (`kobuneSprite`).
2. Its bubble shows **full bottle → kobune**.
   - **With a full bottle:** the bubble's bottle glows, NIMOTSU glows, and tapping the bubble makes the NIMOTSU icon pulse.
   - **Without one:** the bottle is dim and shows its lights so far. A tap shakes it and shows "Train to fill a bottle of hotaru."
3. In NIMOTSU, tap a full bottle. The question reads **bottle → kobune ✓ ✗**.
4. On ✓, the bottle flies from the NIMOTSU icon to the lantern and **is spent** (6 hotaru). The lantern flares and switches to `kobuneLitSprite`.
5. The bubble then moves on to the shimenawa on deck, then SET SAIL.

**Afterwards:**
- The boat stays awake (`kobuneAwakened`). It's lit whenever the avatar is at it and sails with any number of hotaru.
- Players who had already sailed are migrated as awake.

**Pacing:** SHORE's candle now needs a second bottle.

---

## 3. Landing at the Dock (replaces stopping offshore)

1. Every voyage north glides in to the dock.
2. If you haven't landed yet:
   - The boat waits there with the avatar aboard and a mist across the dock.
   - The bubble shows the shimenawa: use it there, or from NIMOTSU.
   - Without one, the empty outline shakes, and SET SAIL is offered to go home.
3. Using it:
   - The shimenawa flies from the boat to the rocks, and `dockRocksShimenawa` takes over (the rope stays hung for good).
   - The mist clears.
   - **Only a small pool around the port lights up**; the rest of the island stays dark, as the user wants.
   - The avatar steps onto the dock.

**Key settings in [`Island.swift`](dojogo/Models/Island.swift):**
- `northDockRocks`: where the rocks image sits (the user liked the stand-ins' spot)
- `northBoat`: where the boat moors
- `northDockStand`: where the avatar stands after landing

---

## 4. NIMOTSU First-Bottle Mark

- **Removed:** the carried light over the avatar (`CarriedLightView`). The user said showing hotaru in NIMOTSU is enough.
- **Added:** when a player fills their **first full bottle ever**, a pulsing lime dot appears at the top left of the NIMOTSU icon until the bag is opened.
- The red badge stays for letters.

---

## 5. Testing

The user does the visual checks on the phone.

**Testing reset (debug builds):** long-press NIMOTSU for 1.5 s. It resets:
- the voyage, landing, shimenawa and SHORE's candle
- the kobune (dark again)
- the first-bottle mark

It also tops the player up to **two full bottles**: one for the lantern, one for SHORE.

**Launch arguments:**

| Argument | What it does |
|---|---|
| `-autoGuest` | Plays as a guest. Combine it with the others. |
| `-worldDebug` | Grants a bottle, takes the shimenawa, and pre-lights the kobune. |
| `-autoLantern` | Walks to the dark kobune and lights it (with `-worldDebug`). |
| `-autoSail` | Sets sail automatically. |
| `-autoLand` | Hangs the shimenawa at the dock automatically. |
| `-autoShrine` | Opens SHORE's close-up. |

---

## 6. Next

- **Shimenawa item art (the user is drawing it):**
  - A rolled-up bundle with a ribbon and shide, about **20×20 px** (24×24 for more detail), saved as `art/shimenawaSprite.png`.
  - When it lands, update every frame from the old 32×10 rope shape to square:
    - NIMOTSU slot ~40 pt
    - bubble ~40 pt
    - flying ~40 pt
    - boat deck ~27 pt (4/3 pt per pixel)
- Add the dock rocks and the shimenawa item to `docs/dojogo_art_list.xlsx` (the user is adding the rocks).
- Still to come: north island GROVE/PLAZA gates, backend sync of the world state, and the external shinai IMU.
