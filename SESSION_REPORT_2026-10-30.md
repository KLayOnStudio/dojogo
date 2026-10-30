# Session Report: October 30, 2026
## The Voyage North: Visible Boat, Fog, Port Light & Docking

---

## Summary

The set-sail feature from Oct 26 had three problems on device:

| Problem | Cause |
|---|---|
| The boat and avatar vanished during the voyage. | The sailing boat was laid out outside the world's coordinate frame, so it was never on screen. |
| The new island looked like it had its own fog. | The fog's lit areas were drawn half a screen too low. |
| Sailing back to the island didn't let you dock. | The bubble only offered SET SAIL. |

All three are fixed, and the voyage was redesigned the way the user described. Everything was verified in the iOS simulator, not on the phone, through new debug launch options and timed screenshots.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**.

| Commit | What |
|---|---|
| `06c7d77` | Landing is one save step; repair stuck saves; reload when the user changes |
| `2dd3190` | First pass: island fog, port light, SHORE at the dock, voyage in legs |
| `a190ff6` | Fixes after the device test: boat visible, fog alignment, landing flow, debug reset |

Also today: the memory notes had split across two folders (`Dev/dojogo` and `Dev/dojogo/dojogo`), so one session couldn't see the other's notes. They are merged now, and future sessions write to both.

---

## What Changed

### 1. Docking (`LocalStorageService`, `MainMapView`)
- **One step:** `landWithShimenawa(on:for:)` spends the rope **and** marks the island landed together, before the animation plays. It used to spend the rope immediately and mark the landing 0.9 s later, so the two could split and leave you offshore with no rope.
- **Repair:** `loadWorld` fixes saves that are already stuck. If the boat's shimenawa was taken and none is held, the north island is marked landed. This holds while the boat's rope is the only shimenawa in the game.
- **Account loading late:** world progress reloads when `authViewModel.currentUser?.id` changes, so the map can't stay on the "guest" save.
- **During landing:** the offshore bubble is hidden (`isLanding`). Before, it flashed an empty rope outline and SET SAIL while the rope flew, which looked like "it only lets me set sail".
- **After landing:** the avatar stands on the dock (`WorldLayout.northDockStand`), not over the water.

### 2. Fog (`WorldFogView`)
- **Alignment bug fixed:** the fog layer's origin was `(-1.5, -3.0)` but should be `(-1.5, -2.5)`. The layer is 4×5 screens, centered on the home map and lifted half a screen. With the wrong origin, every lit area was drawn half a screen too low. That's why the north island used to look lit and why the route looked dark.
- **The north island is uncharted water.** It has no separate island fog, and it's no longer in the lit areas.
- **Lit areas:**
  - the home island
  - the route north, which now reaches up to the mist below the pier
  - the port, once landed: an ellipse around `WorldLayout.northPortLight`, animated by `portLight` and staying lit
- **Darkness:** raised from 0.78 to **0.9** so the island is properly hidden. This also darkens the uncharted water around home.
- **Gates draw above the fog,** so only gates in light show. SHORE fades in with the port light; GROVE and PLAZA stay hidden until their areas get lit.

### 3. SHORE moves to the dock (`Island.swift`)
- SHORE (id 101, "the shrine by the pier") now sits on land beside the pier at (0.38, 0.58). It's the island's first stage, inside the port light (`WorldLayout.northDockStageId`).
- **Still locked:** tapping it does nothing yet. **Open question for the user:** open it on landing, or need its candle (1 bottle) as planned?

### 4. The voyage, in legs (`setSail` + `sailLeg`)
The boat and the camera are stepped together every frame (~60 fps) by `sailLeg(duration, boat:, camera:)`, with ease-in-out. `WorldCamera.pinning(_:atScreenY:scale:)` keeps the boat at a fixed height on screen while zooming.

**Northbound:**
1. **1.6 s:** the boat and avatar round the home island's north-west shore (bending past `homeSailBend`) to `homeSailTop`. The camera rises so the boat sits top-center, at 24% of the screen height.
2. **1.0 s:** the camera zooms out to `voyageScale` = 0.6, with the boat held in place on screen.
3. **4.0 s:** the boat sails slowly north while the screen pans to `northArrival`. On screen, the boat drifts down to near the south port.
4. **Not landed yet:** the boat stops at the mist and the camera stays zoomed out. Tying the shimenawa lights the port first, then the boat and camera move in until the island fills the screen (1.4 s).
5. **Already landed:** the boat glides straight to the pier as the camera zooms to `.north` (1.4 s).

**Homebound** mirrors it:
1. **1.6 s:** the boat pulls out to `northSailBottom`, pinned at 85% of the screen height.
2. **1.0 s:** the camera zooms out.
3. **4.0 s:** the boat sails south to `homeSailTop` while the camera pans to `homeArrival`.
4. **1.6 s:** the boat rounds into the home dock as the camera zooms to `.home`.

**Other details:**
- `SailingBoatView` now takes a position and facing. The avatar rides on deck at 0.55× and the boat rocks gently.
- The avatar also stays aboard while waiting offshore.
- The boat bubble is counter-scaled, so it stays normal size while zoomed out.

### 5. Testing tools (debug builds only)
- **Long-press NIMOTSU (1.5 s):** resets the voyage. You're back home, the shimenawa is back on the boat, the north island isn't landed, and you get a full bottle if short. For replaying the voyage on device.
- **Launch arguments,** for the simulator or an Xcode scheme:

  | Argument | Effect |
  |---|---|
  | `-autoGuest` | Enter guest mode on launch (a fresh guest id each launch = fresh save) |
  | `-worldDebug` | Grant a bottle and take the boat's rope |
  | `-autoSail` | Set sail 2 s after the map appears |
  | `-autoLand` | Tie the rope at the mist |
  | `-autoReturn` | Sail home 4 s after landing (use with `-autoLand`) |

- **Simulator recipe:**
  - iPhone 17, iOS 26.4 (`8C4DE55D-…`). The iOS 17 simulators are too old: the deployment target is 18.5.
  - Build with `-derivedDataPath` in the scratchpad.
  - Then run `xcrun simctl launch … studio.klayon.dojogo -autoGuest -worldDebug -autoSail -autoLand`, and take screenshots with `xcrun simctl io <id> screenshot`.

---

## Notes and Gotchas

- **The world layer is a ZStack whose largest child is 4×5 screens.** Any world-positioned view (using `.position` in world screen units) must be wrapped in `.frame(width: screen.w, height: screen.h)` like the island layers. Otherwise its coordinates don't line up and it lands off screen.
- **The repo's `CLAUDE.md` is a wrong generic template** (TypeScript/npm). It's worth rewriting for the real Swift + Azure Functions setup.
- **The lit route** shows as a soft-edged rectangle of lit sea under the north island. It works, but the shape could look more natural later.

---

## Next Steps

1. **User tests on the phone:** long-press NIMOTSU to reset, then sail, land, and sail back. Tune:
   - the boat's position on screen
   - the 0.6 zoom
   - the 4 s crossing
   - the port light's size
   - the fog darkness (0.9)
2. **Decide on SHORE:** open on landing, or a candle (1 bottle)?
3. **North island gates** (milestone 2): candles, the shrine zoom-in from `a47f98d`, training at stages 101–103. Lighting each gate's area would also reveal GROVE and PLAZA.
4. **Later:** backend sync of hotaru and world progress (needed before release and for Android), sprites in the catch scene, more islands.
