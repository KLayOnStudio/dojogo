# Session Report: October 15, 2026
## Strike Detection, Glitter Shatter, Firefly Hotaru & the Island Plan

---

## Summary

We made the moment of the cut feel physical. The app now detects the tenouchi stop live from the motion sensors. On a strike, the lit screen bursts into glitter, harder for sharper cuts, and some of it stays on as embers. Hotaru now behave like real fireflies. They blink fully on and off and fly in short darts with sudden turns. They are also much easier to catch.

We prototyped unlocking stages by lighting shrine candles with hotaru. Then we decided to **keep the first island as it was** and save the unlock mechanic for a **new island**. On the new island, filled hotaru **lanterns** will open stages and light the way for the boat.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**, because more changes are coming.

| Commit | What |
|---|---|
| `5c8ab72` | Strike detection, glitter shatter, firefly hotaru |
| `a47f98d` | Prototype: unlock stages by lighting shrine candles (kept for reference) |
| `b61f508` | Revert the candles on the first island, back to the original swing rules |

---

## What We Built

### 1. Strike (tenouchi) detection (`StrikeDetector.swift`)
- **Live:** it runs on every motion reading, 100 per second, through a new `onSample` hook on the IMU managers. The old swing check runs only once a second.
- **Strike:** rotation peaks at **≥ 6 rad/s**, then collapses to **≤ 40%** of the peak within **120 ms**.
- **Bounce:** the shinai rotating back along the swing axis. It's measured and logged only, not required.
- **Effect:** a strike inside the cue window ends the swing immediately, so zanshin starts on the cut.
- **Fallback:** a swing that isn't detected as a strike still uses the old swing-end ember scatter.
- **Tuning:** the Xcode console logs each swing:
  ```
  🥢 STRIKE  peak 12.3 rad/s  stop 64 ms  accel 31.0 m/s²
  🥢   intensity 0.36
  🥢   bounce 2.1 rad/s ✓
  🥢 slow stop  peak 9.8 rad/s  stop 210 ms (max 120)
  ```
  The thresholds are **untuned guesses** and need real swings from the phone.

### 2. Light shattering into glitter (`CueLightEmberView.swift`, `Shatter`)
- **Pixelize:** at the strike, the lit screen becomes **12 pt tiles** in warm amber to near-white shades.
- **Burst:** about 160 small clusters burst out from just above the center of the screen. Each tile then drifts away from its cluster, so clusters dissolve into sparkles that slow down and float.
- **Sparkle:** tiles twinkle near-white and shrink from 12 to 3 pt as they fade over about 1–1.4 s. Overlaps glow brighter (`.plusLighter` blend) so it reads as light.
- **Burst speed follows the strike's peak acceleration:** 15–60 m/s² maps to 0.35×–1.6× speed. This range is also a guess.
- **Survivors:** 30–80 tiles stay on as the usual drifting embers.
- **Looks we tried and rejected:** individual 6 pt tiles ("sand falling") and solid Voronoi glass shards with crack lines ("too much like breaking glass").

### 3. Removed the sliding background
- **The slides:** both the zanshin (bottom→top) and RESET (top→bottom) slides are gone, and `CurtainOverlay` is deleted. The embers carry that moment now.
- **Timing:** the settle-timing logic behind them still runs.

### 4. Hotaru as fireflies
- **Blink:** fully on, then **completely dark** for half of each 2.5–4 s cycle. They keep moving and can still be caught while dark.
- **Flight:**
  - short darts at 25–75 pt/s with a slight flutter
  - a **sudden 60–150° turn** every 0.4–1.6 s
  - hovering 20% of the time
  - turning back near the screen edges
- **Easier catch:** a touch anywhere inside the outer glow at its largest counts, plus finger slop (minimum radius 50 pt).

### 5. Shrine candles: prototyped, then parked (`a47f98d`)
- **Dark shrines:** locked stages became dark shrines. Tapping one zoomed into a dim candle scene.
- **Lighting:** held hotaru flew in one by one to light candles (1 hotaru each, stored locally). The gate lit up and HAJIME appeared.
- **Why it was reverted:** 2–3 hotaru per stage is far too cheap when each stage used to take 100–200 swings. Also, the first island should stay as a memento.
- **Reuse:** the shrine scene, flight animation and storage functions are the starting point for lanterns.

---

## Decisions

1. **The first island stays as it was.** It keeps the original torii gates, and finishing a stage's swings opens the next one. It does keep the new in-session effects: light, shatter, embers, hotaru and the catch scene.
2. **New features live on a new island.** It's reached by boat across a **dark ocean**.
3. **Lanterns replace bottles and candles.**
   - **Filling:** the end-of-session bottle becomes a **lantern** that you fill with hotaru.
   - **Opening stages:** a **filled lantern** is placed at a new island's stage to open it.
   - **Sailing:** filled lanterns also let you **set sail**, lighting the dark ocean.
4. **Cost:** a stage should cost much more than 2–3 hotaru, comparable to the old 100–200 swings per stage. Lantern capacity is the lever for this.

---

## Next Session

1. **Guiding users to the boat:** how a player discovers that the boat and the new island exist.
2. **Lanterns:**
   - Capacity: how many hotaru fill one.
   - How filling carries across sessions.
   - What a full lantern looks like.
   - Placing one to open a stage.
   - Using lanterns to sail.
3. **The new island:** its map, its stages, and how many lanterns each stage costs.
4. **Still pending from before:** tuning the strike thresholds with real swings, a backend for hotaru/lanterns, and pixel art for the hotaru, lantern and embers.
