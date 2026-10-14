# Session Report: October 14, 2026
## Hotaru Mini Game: Cue Light → Embers → Fireflies → Bottle

---

## Summary

We built the first playable version of the hotaru (firefly) mini game in guided sessions. Each "Men!" cue now turns on a warm light. A swing that finishes inside the cue window scatters that light into drifting embers. Three proper swings in a row pull the embers together under gravity into a glowing hotaru. After Yame, the user catches the hotaru in a bottle before the report. It works on device, and the user is happy with the feel.

Everything is committed as `85e5b19` on branch `hotaru-swing-minigame`. It is **not merged to main or pushed** yet.

Also today: the iPhone had stopped connecting to Xcode over Wi-Fi. Pairing once over a USB cable fixed it. Xcode 26.4.1 is installed and 26.6 is available.

---

## The Concept (agreed design)

1. **Cue:** a bright, warm light flashes on screen, noticeable in peripheral vision while swinging.
2. **Window:** the user must swing while the light is on.
3. **Proper swing:** the light scatters into embers that drift around and fade over their life, changing color as they go.
4. **Streak:** consecutive proper swings fill the screen with embers. At the threshold, the embers form a **hotaru**.
5. **Hotaru:** it flies around, dimmed and not distracting.
6. **Collection:** the user collects hotaru at the end of the session, like collecting items in Pokémon Go.
7. **Currency (future):** hotaru unlock progress. Release them to light a dark **shrine** and unlock a stage, or spend them to **sail a boat** to other islands.
8. **Per-stage tuning (future):** each stage sets its own streak threshold and window. The first stage uses 2–3 swings and a window of about 2–3s, getting stricter later.

---

## What We Built

### 1. Warm cue light (`CueLightEmberView.swift`)
- **Light:** on each Men! cue, a warm amber light covers the screen at 90% opacity and dims to nothing over 2s.
- **Countdown:** the 3-2-1 countdown keeps its green flash.

### 2. Proper swing + embers
- **Proper swing:** the swing detector counts the swing and it ends within `swingWindowSec` = 3s of the cue. There's no separate impact check yet.
- **Scatter:** the light cuts out in 0.18s and breaks into 24–64 square pixel embers. More light left at the moment of the swing means more embers.
- **Motion:**
  - burst outward from screen center, tilted upward, slowing with drag
  - then a steady drift outward and upward
  - side-to-side sway (±14pt) plus vertical bob (±6pt)
- **Look:**
  - slow blink between 35–100% brightness, one blink every 1.5–3s, out of step across embers
  - color cools from pale gold → amber → orange-red → dark red, then fades
  - positions snap to a 2pt pixel grid
- **Lifetime follows the cue rhythm:** about 1.6× the last cue-to-cue interval. At the next swing a burst is red and fading, and by the swing after that it's gone.

### 3. Hotaru formation
- **Streak:** 3 consecutive proper swings (`hotaruStreak`) form a hotaru. An early or late swing resets the streak, using a simple hard-coded count.
- **Gathering:** about 0.8s later, every live ember becomes a particle with mass = pixel area.
  - Particles pull on each other with real inverse-square gravity, all pairs, softened so close encounters stay stable.
  - A heavy seed is placed at the densest spot, so the result is always **one** cluster.
- **Growth:** absorbed embers grow a solid highlighter-lime circle with radius 4–18pt. Embers shift toward lime as they approach.
- **After forming:** the hotaru follows a slow looping path, dimmed and pulsing, for the rest of the session.

### 4. Catch scene after Yame
- **When:** it plays only if at least one hotaru formed. Otherwise the report opens directly as before.
- **Scene:**
  - The UI fades out and the screen dims.
  - Hotaru pulse brighter and their glow swells.
  - **No instructions:** the user is trusted to touch the lights.
- **Catching:** a touch sends the hotaru arcing up and away, shrinking as if receding, then down into a placeholder rectangle "bottle". The bottle fills and caught hotaru blink inside.
- **Escaping:** uncaught hotaru drift off screen after 4–5.5s.
- **Ending:** once none are left, whether caught or flown away, the report opens. Nobody gets stuck.

### 5. Hotaru count
- **On screen:** "× N" beside the bottle, hidden until the first catch, popping on each landing.
- **Report:** a new row reads **HOTARU: +N (M TOTAL)**.
- **Storage:** the total is stored **locally only** (`LocalStorageService.addHotaru` / `getHotaruCount`) and saved separately for each user.

---

## Files

| File | Change |
|---|---|
| `dojogo/Views/CueLightEmberView.swift` | **New.** Light, embers, gathering, hotaru, catch scene, bottle |
| `dojogo/Services/CueManager.swift` | Swing window, proper-swing streak, `warmLightTrigger` / `properSwingTrigger` / `hotaruTrigger` |
| `dojogo/Views/GuidedSessionOverlays.swift` | Uses `CueLightEmberView`; passes the catch scene settings through |
| `dojogo/Views/ActionView.swift` | Catch scene between Yame and the report; saves the hotaru total |
| `dojogo/Views/ReportView.swift` | HOTARU row |
| `dojogo/Services/LocalStorageService.swift` | Per-user hotaru total |

Main tuning settings:
- **`CueManager.Config`:** `warmLightFadeSec`, `swingWindowSec`, `hotaruStreak`
- **`CueLightEmberView.swift`:** the static settings at the top of each type

---

## Next Steps

1. **Backend:** store and sync the hotaru total (API + DB) so it survives reinstalls and devices. This is the next session's focus.
2. **More generous tapping:** the catch hit area is currently max(44pt, 3× radius). The user says it could be bigger.
3. **Merge:** merge `hotaru-swing-minigame` into main once the backend direction is settled.
4. **Per-stage settings:** move the threshold and window into `Stage.swift`.
5. **Spending hotaru:** shrine lighting to unlock stages, and the boat to other islands. Decide how this fits with the Komainu gate guardian.
6. **Art:** pixel-art bottle and hotaru sprites, and optionally multiple clusters.
