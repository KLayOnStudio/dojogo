# Session Report: December 7, 2026
## Tsuba Island Polish + the Forest Log Stage (pre-release push)

---

## START HERE NEXT SESSION (user's request)

1. **Dock rocks position:** the rocks look awkwardly placed. **Shift them up a little** (`WorldLayout.northDockRocks`, currently `northPixel(19, 71)`). The user may also tinker with their scale (`DockRocksArt.pointsPerPixel`, 8/3).
2. **Wave animation:** "a little awkward". When the wave layer moves, **a gap opens between the water and the land**. Overall it's good but needs improving.
   - The cause: `tsubashimaWaves` shifts ±1 art px while the island layer stays still, so foam pixels next to the shore leave empty pixels behind.
   - Fix ideas:
     - keep the foam pixels that touch land fixed (in the base layer)
     - or animate by swapping/flickering wave colours in place instead of moving them
     - or shift only the outer wave pixels

---

## Context

- **The user wants to release the update by the end of the year** (~2 weeks) and is polishing the front end.
- **The security issue** (prod DB password in the public repo) is **deliberately deferred** by the user.
- Everything is committed locally on `hotaru-swing-minigame`. **Not pushed.**

| Commit | What |
|---|---|
| `9e1e900` | Island art laid out in the safe-area frame (everything had drifted 8–20 pt down); forest onto green; half-dark silhouette |
| `c99cdc2` | Whole screen half-dark once landed; only OPEN stages lit; nearby lights merge into one circle |
| `1881754` | Forest log stage: straight cuts split the log, logs saved, report + NIMOTSU |
| `8d78b01` | Misses crack in the tilt direction; end-of-session log catch game; logs box in NIMOTSU |
| `933df90` | All places visible; tap once to walk, again to enter; (bridge, later removed) |
| `94ec1bc` | Land on the west side; volcano placeholder |
| `0addb55` | Island loop redesign: SW dock, rock pile, forest blocks north, volcano stage, waves animated, bridge removed |
| `97ec3c3` | Forest clears tree by tree (stumps), no path drawing |

---

## 1. Tsuba Island Layout and Lighting

**Alignment fix:** the island image ignored the safe area while everything on it didn't, so everything drifted down.
- The image is now in the map frame.
- `northPixel` reference is 402×778 pt and `northArtScale` 0.74 (≈6 pt per art pixel).

**Lighting:**
- **Before landing:** full dark.
- **Once the shimenawa is tied:** the whole screen goes half-dark (`WorldFogView.islandReveal` 0.5).
- **Fully lit:** the port, plus **open** stages (candles lit) and the forest.
- **Merging:** nearby lights merge into one enclosing circle, which grows when a stage opens.

**The island loop (user's design):**

| Part | Where / what |
|---|---|
| Dock | South-west: rocks (19, 71), boat (6, 77). You land and stand left of SHORE (22, 61) |
| Rock pile | East of SHORE (47, 60): closes the south shore |
| Forest (log stage) | Middle-west (22, 46): blocks the way north |
| The way north | Opens at **10 logs cut** in total (not spent). One left tree becomes a stump per 3 logs |
| After that | North-west gate (17, 33) → **VOLCANO stage** (105, on the north rim) → east gate (51, 46) |
| SHORE | (35, 57) |

- **Navigation:** every place is visible once landed. **Tap once to walk there, again to open the intro** (ShrineFocusView, also used for the forest and the volcano with their own enlarged pictures).
- **Before the way is open:** tapping past the forest walks to the forest and shows "THE FOREST BLOCKS THE WAY", logs cut / 10.
- **The bridge idea was dropped.**
- **Logs** will later build the **bigger ship to the next island** (deferred).

**Placeholders (code-drawn, waiting for the user's art):**
- forest pines and stumps
- volcano
- rock pile
- log background
- log icon (`logSprite`, generated; draw `art/logSprite.png` to replace it)

**Waves:** `tools/split_island_waves.py` splits `art/tsubashimaSprite.png` into `tsubashimaBase` + `tsubashimaWaves`. The waves lap ±1 px and shimmer. **Re-run the script after editing the island art.**

## 2. Forest Log Stage

**Straightness (`StrikeDetector`):** the world-frame ω·ωᵀ is summed per swing; at the strike, the main axis is found by power iteration.
- **Straight** = tilt < 7° and twist < 8%. The user confirmed detection "working pretty well".
- **`tiltSignedDeg`** gives the crack side. The sign is unverified on device; flip it in `straightness()` if the crack shows on the wrong side.

**The session (`CueManager.logMode`):**
- The log background glows on the cue.
- **A straight cut on cue:** the log splits straight down and earns +1.
- **A miss:** the log cracks from the corner it leaned from (or a short centre crack) and shudders.

**After the session (`LogCatchView`):** logs fall slowly, and the player slides NIMOTSU to catch them.
- The first 2 fall into the bag.
- Missed logs are lost.
- The report shows LOGS +n, and NIMOTSU has a logs box with a count.

## 3. Debug Launch Arguments (new)

| Argument | What it does |
|---|---|
| `-revealNorth` | Show all north places |
| `-openNorth` | Treat all north stages as open |
| `-clearPath` | Cleared forest (3 stumps) |
| `-logPreview` | Log cut and crack loop |
| `-logCatchPreview` | The catch game with 5 logs |

Island check: `-autoGuest -worldDebug -autoSail -autoLand`, screenshot ~28 s after launch.

---

## Next

1. **Dock rocks position** and **the wave gap** (see the top).
2. **Device checks:**
   - the crack direction
   - the catch game feel
   - the forest stumps after real sessions
   - the volcano and east gate after the way opens
3. **User art when ready:** volcano, log, forest, rocks, torii colour for this island.
4. **Release prep (end of year):**
   - testing pass
   - TestFlight (manual)
   - backend sync of logs/world state is still local-only
5. **Deferred:**
   - the security fix
   - the user swing analysis
   - the shinai sensor in sessions
   - the bigger ship (logs)
