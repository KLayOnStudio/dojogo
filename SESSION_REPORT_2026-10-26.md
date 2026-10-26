# Session Report: October 23–26, 2026
## Shinai Sensor Plan & the North Island

---

## Summary

Two threads this session. First, we **planned the external IMU sensor**: one controller, a main IMU at the tsuba, and an optional wired second IMU at the bottom of the tsuka, with every alternative kept open. Draft app code exists but is waiting on the controller sketch. Second, we **built the first new island**: a world map you can zoom out of, a new voyage boat, a placeholder north island across a lit stretch of sea, and landing with a **shimenawa** as the key. There's also a **NIMOTSU** bag for what you carry. It works on device, and the user is happy with the progress.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**.

| Commit | What |
|---|---|
| `f4f0605` | WIP: external shinai sensor draft + plan |
| `b53a6cb` | North island: world map, voyage boat, shimenawa landing, NIMOTSU bag |

---

## 1. External shinai sensor (planning)

Full plan: [`docs/SHINAI_SENSOR_PLAN.md`](docs/SHINAI_SENSOR_PLAN.md). The hardware is a Seeed XIAO nRF52840 Sense + GY-BMI160. The user is writing the controller sketch.

**Decisions**
- **One controller, two wired IMUs:** main at the tsuba, optional second at the bottom of the tsuka, ~30 cm apart. One clock means the two IMUs are only ≈0.3–0.6 ms apart (constant, correctable).
- **Also being tested:** two controllers with one IMU each, and **phone + one external IMU** (the phone keeps its screen for live feedback).
- **What the sketch sends:** raw counts + controller timestamps + sequence numbers, at ±16 g / ±2000 °/s, 200 Hz. The phone does all the processing.
- **The format doesn't depend on the setup:** every sample is tagged with its sensor role.
- **Standing rule:** always design with an external IMU as an alternate sensor option.

**Timing, as explained**
- **The main error is Bluetooth's schedule,** not the sample rate. Each device only transmits at its own connection events (~15 ms on iOS), so arrival time varies by 0–15 ms.
- **Aligning two controllers:**
  - cross-correlate the gyro rotation speed |ω| (identical on a rigid shinai), plus strike or tap spikes
  - ≈0.1–0.3 ms accuracy, ready ~50 ms after each tenouchi stop, and it tracks clock drift per swing
- **The upgrade path if ever needed:** the main board relays the second with radio-level sync, ≈10 µs.
- **Loose tsuba:** it can twist and rattle, so mount the sensor rigid to the shaft. Timing alignment still works on the cutting rotation; the app should flag a loose mount.

**Draft code (`f4f0605`, needs the final sketch format)**
- `IMUSource` protocol
- `ShinaiSensorManager` (Bluetooth), `SensorPacketDecoder`, `IMUPreprocessor` (clock mapping, Madgwick)
- `SensorDebugView` and a "Shinai Sensor" mode
- a single-IMU example sketch in `firmware/`, for reference only

**Open:** trajectory goal; BMI160 vs. the onboard IMU; power; what happens on a mid-session disconnect; a backend `sensor` mode (the DB enum only allows mount/phone/other); the gravity mismatch in `IMU_PARQUET_SCHEMA.md`.

---

## 2. Island and progression design

- **Fast reward, especially at the start.** The first new gate should open within ~1.5–2 min of play.
- **Hotaru economy:**
  - **Bottles:** 6 hotaru per bottle (not final). Prices are counted **in hotaru** internally, and the UI says "bottle".
  - **Candles:** 1 candle = 1 bottle. The first new gate needs 1 bottle (~24–30 swings); later gates 3–5 bottles (~72–120 swings), rising overall but not strictly.
  - **Containers:** bigger ones come later as upgrades (jar ~12, lantern ~24).
- **Cue cycle, measured from code:** ~3.5–4.5 s per swing on later stages, ~5–6 s on WARM UP. Zanshin and reset each enforce a ≥1 s pause.
- **The first island stays exactly as it was,** as a memento. Swings unlock its gates.
- **Moving between islands:**
  - Other islands can be **seen but not landed on**, and the dark sea is lit by hotaru.
  - **Proposed light model:** the route to an island you've landed on stays lit; exploring further costs bottles (travel range).
  - The **first sail is free** (the route is already lit), and the first bottle is kept for the new island's first gate.
- **Landing key = shimenawa.** The omamori is **saved for something else later**. The first shimenawa comes with the boat; later ones will come from clearing an island's last stage.
- **New islands are reached by sailing north** (a portrait screen has more room that way).

---

## 3. What we built (`b53a6cb`)

### World view (`Views/World/WorldViews.swift`, `Models/Island.swift`)
- **Layout:** the home map is unchanged. The placeholder north island sits 1.25 screen-heights above it, with generated sea around both.
- **Camera:** `WorldCamera` animates between home, **overview** (½ size) and north. The top bar and bottom nav stay fixed.
- **Fog:** it darkens the three unexplored directions; the route north is lit.
- **Sailing:** zoom out (1.1 s), sail along a curve (2.6 s), zoom in (1.1 s). Sailing home is the reverse.

### Voyage boat
- **A new small boat** (`kobune`) off the home island's north-west shore. The old free-practice ship is untouched.
- **Interaction, all without text:**
  1. Tap the boat → the avatar walks over.
  2. **Without a full bottle:** the bubble shows the bottle filling, and the rope on deck stays unlit.
  3. **With a full bottle:** the lantern lights, and the **shimenawa on deck glows**. The bubble offers the glowing rope; tap it and it **flies into the NIMOTSU icon**.
  4. Then the bubble shows **SET SAIL**.

### Landing with a shimenawa
- **Arrival:** at an island you haven't landed on, the boat **stops offshore behind a mist**.
- **With a shimenawa:** the bubble shows it pulsing and NIMOTSU glows (it works from either). The rope flies to the pier and **ties there as the permanent mark**, the mist clears, and the boat docks.
- **Without one:** a dim empty outline **shakes with an error buzz**, plus SET SAIL back. This teaches "you need a shimenawa to land" for future islands.

### NIMOTSU bag (`Views/World/ItemBagView.swift`)
- **The icon:** a furoshiki, leftmost in the bottom nav (the user likes the wrapping-cloth look).
- **Inside:** 8 bottle slots (full ones glow, the one being filled shows its level), the hotaru count, and keepsake slots (the shimenawa is usable here while offshore).
- **On the avatar:** a small glowing lime pixel while carrying hotaru, pulsing once a bottle is full.

### Placeholder art (`tools/make_sprites.swift`)
- **How it's made:** a Swift script draws pixel sprites from character grids in the home map's palette. Run `swift tools/make_sprites.swift dojogo/Assets.xcassets` to regenerate.
- **Sprites:** hotaru, bottle, candle, omamori, shimenawa, kobune (lit and unlit), furoshiki.
- **`newIslandMap`:** generated 64×96 and scaled ×16 like MapVer0. It's smaller and higher so the pier clears the bottom nav.
- **The user will draw the real art** once the coding is done.

### Storage (local only)
- Islands landed on (key bumped to v2), the current island, shimenawa held, and whether the boat's shimenawa has been taken.

---

## 4. Notes and gotchas

- **Builds:**
  - Xcode's DerivedData lives on the external drive `/Volumes/Crucial_X10`.
  - **If the drive disconnects, Xcode loses its packages** ("Missing package product 'Auth0'"). Fixed by re-resolving packages once the drive was back.
  - "No permission … SourcePackages" can mean macOS is blocking Xcode from removable volumes (System Settings → Privacy & Security → Files & Folders).
  - My command-line builds use a separate scratch DerivedData.
- **SwiftUI:** if the only content of a Button's label has `.allowsHitTesting(false)`, the button can't be tapped. That's why the bubble wasn't tappable at first.

---

## 5. Next steps

1. **North island gates:**
   - dark gates whose candles each take **one bottle** (6 hotaru)
   - reuse the zoom-in shrine from the parked prototype `a47f98d`
   - training at stages 101–103
   - first gate: 1 candle
2. **Fast start:** 2-swing hotaru streak on the first stage and longer catch time for new players (suggested, not yet confirmed).
3. **Sprites in the catch scene:** bottle sprite instead of the rectangle, hotaru sprite.
4. **Later:**
   - travel range and lighting more sea with bottles
   - more islands and earning shimenawa
   - a use for the omamori
   - bigger containers
   - backend sync of hotaru and world progress
5. **Optional:** a debug shortcut that grants a bottle and resets the boat and landing, for testing.
6. **Sensor:** adapt the draft receiver once the controller sketch's wire format is settled.
