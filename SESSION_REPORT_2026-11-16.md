# Session Report: November 16, 2026
## Shinai Sensors: Two Sensors, Raw Recording, New Sketch, Batching

---

## Summary

- **Two sensors:** the app connects the shinai sensors as **TSUBA (main, required)** and **TSUKA (optional)**.
- **Raw recording:** the app records both sensors' raw data to a CSV.
- **New sketch:** one sketch for both controllers, with unique names, ±16 g and batching.
- **The first real test** showed that Bluetooth delivered only **86 of 200 samples/s**. With batching it's now **~200/s at 25 packets/s**, confirmed on the phone with the tsuba board.
- **Two-controller alignment works:** matching the rotation curves lines up the two clocks to **±0.3 ms** per window, with the IMU measuring at 1600 Hz. The two-controller setup is viable.

All of it is committed locally on `hotaru-swing-minigame`. It is **not pushed**.

| Commit | What |
|---|---|
| `6b201cd` | Connect tsuba + tsuka together, raw CSV recording, two-sensor test screen |
| `548e1e9` | Tsuba required, tsuka optional |
| `42ec0d3` | kendoIMU sketch (both roles, unique ID name, ±16 g); app measures the accel range from gravity |
| `9847eaf` | Batched sketch (8 samples/packet); the app reads batches on the same service |
| `48f8939` | Sketch finds the BMI160 at 0x68 or 0x69 and prints an I2C scan when missing |
| `fe1a411` | Sensor test screen keeps the phone awake |
| `7958d36` | IMU measures at 1600 Hz (OSR4), read at 200 Hz |
| `cde521b` | Alignment results, analysis script (`tools/sensor_analysis/`) |

---

## 1. Sensor Roles (user's rules)

- **The role comes from the advertised name:**
  - **TSUBA:** `KendoIMU_tsuba_XXXX`, or the older plain `KendoIMU`. It's the **main** sensor: required for sensor sessions, and swing/strike detection runs on it.
  - **TSUKA:** `KendoIMU_tsuka_XXXX`. It's **optional**, for better trajectory reconstruction.
- **One or two sensors:** the app decides from what's connected at session start (`sessionRoles`, saved in the session's device description). A tsuka dropping mid-session doesn't stop the session.
- **Pairing:**
  - The first time, the user taps each sensor in the FOUND list.
  - The phone then remembers each device by its iOS ID, not its name, and reconnects automatically.
  - A sensor accepts one phone at a time.

## 2. Firmware: `firmware/kendoIMU/kendoIMU.ino`

- **One sketch for both boards.** Set `#define SENSOR_ROLE "tsuba"` or `"tsuka"` before uploading.
- **Name:** `KendoIMU_<role>_<last 4 hex of the BT address>`, fixed per board, so it can go on a sticker.
  - The tsuba board is **1B48**.
  - iOS hides hardware addresses from apps, which is why the unique ID has to come from the firmware.
- **Range:** ±16 g, ±2000 °/s. Swings reached 7.5 g and 917 °/s, so ±2 g would clip.
- **Timing:** an exact 200 Hz grid. Each sample keeps its real read time.
- **Batching:** 8 samples per notification (120 bytes), with a sequence number in each.
  - Layout: `[ver=1][n][seq u16][t0 u32] + n × [dt u16][gyro i16×3][accel i16×3]`.
- **LED:** slow blink = waiting for the phone, solid = connected, fast flashing = BMI160 not found.
- **Connection interval:** the sketch asks for 15–30 ms (`BLE.setConnectionInterval`).
- **Status:** running on both boards.
  - **Tsuba 1B48:** BMI160 at 0x68.
  - **Tsuka 0CA5:** BMI160 at **0x69**. Its SDO pin is pulled high, so the old sketch's fixed 0x68 never found it.
- **Finding the IMU:** the sketch tries 0x68 and 0x69 with retries, and prints an I2C scan to Serial when no BMI160 is found (commit `48f8939`).

## 3. App

- **`ShinaiSensorManager`** is multi-link. Each sensor has its own decoder, preprocessor (clock mapping, orientation) and stats.
- **Accel range:** measured from gravity in the first ~0.3 s (16384 counts per g at ±2 g, 2048 at ±16 g). The old and new sketches both work.
- **Packet types:** batched and 26-byte packets on the same service are told apart by size.
- **Raw recording (`SensorRawRecorder`):** a CSV in `Documents/sensor_recordings/`:
  - columns: role, device µs, phone arrival ns, raw counts, BMI160 sensor time and temperature (26-byte sketch only)
  - shared with SHARE (AirDrop) from the test screen
  - Files-app access is deliberately off, since session reports also live in Documents
- **Test screen (`SensorDebugView`):** per sensor it shows:
  - packets (batch size and bytes)
  - received/s, sensor clock rate
  - longest gap, missing samples, lost and truncated packets
  - range, clipped samples
  - live values
  - Both |ω| traces are overlaid (tsuba lime, tsuka cyan), with REC / SHARE.

## 4. The First Test (`firmware/test_data/2026-11-16_131251_test.csv`, unbatched)

- **Delivery:** 30 s and ~8 swings, but only **86 samples/s** arrived (**58% lost**). Gaps reached 145 ms, and the delay was 25 ms median, 226 ms worst.
- **Cause:** one sample per notification. iOS exchanges data every ~30 ms with only a few notifications each time, and `writeValue` blocking stalled the sampling loop too.
- **After batching:** ~198–208 samples/s at 25 packets/s on the phone.

## 5. Two-Sensor Time Alignment (plan, explained to the user)

**The problem:** each controller has its own clock. The two differ by:
- an offset, which resets when a board restarts
- drift of ~0.5–2.5 ms per minute
- a sampling phase difference

**Layer 1, rough alignment:** from arrival times, good to a few ms.

**Layer 2, precise alignment:** for each swing:
- normalised cross-correlation of |ω| (rotation speed, which is the same at both ends of a rigid shinai)
- the sum of squared differences, using whole-sample shifts plus a parabola fit for sub-sample precision
- expected accuracy ~0.1–0.3 ms
- if it isn't sharp enough, try angular acceleration instead

**Layer 3:** a line fit through the per-swing offsets gives offset + drift, kept updated by every swing. Then the tsuka samples are interpolated onto the tsuba's timestamps.

**Notes:**
- Live effects use the tsuba alone, so they need no alignment. Two-sensor results are computed after each swing.
- After alignment, if the two sensors disagree on the rotation, that means a loose mount.
- The user accepts tens of ms of delay for effects ("things cracking with some delay").

---

## 6. Two-Sensor Tests (later the same day)

| Recording | Setup | Result |
|---|---|---|
| `140312` | One sensor in each hand | Not rigid (rotations only half matched), so alignment is meaningless. ~5 s pause |
| `141501` | Taped together, gentle swings | Rigid (7%). Per swing the offset was −2.0 ms ±0.9 ms. A 9 s pause |
| `144331` | Taped, 1 min random twists | No pauses, 199.9/s each. −3.8 ms, **drift +25–30 ppm**, scatter **±0.8 ms** |
| `150309` | Same, IMU measuring at **1600 Hz** (OSR4) | 80 s, 200/s, rigid 3%. −2.5 ms, drift +11–14 ppm, scatter **±0.3 ms** (max ~1 ms) |

**Findings:**
- **The pauses** came from the phone's screen locking about 26 s after REC, which paused the app. The test screen now keeps the screen awake (`fe1a411`).
- **The ±0.8 ms scatter** came from the IMU sampling at 200 Hz on its own clock while the board read the latest value at 200 Hz on another, so values were up to 5 ms old. Measuring at 1600 Hz and reading at 200 Hz cut the scatter to ±0.3 ms (`7958d36`).
- **Drift differs between runs** (11–30 ppm), so the alignment must keep updating.
- **Matching method:**
  - |ω| and 3-axis matching agree.
  - The rate of change of |ω| was too noisy without smoothing.
  - Random motion works as well as swings, as long as it rotates.
- **Analysis script:** `tools/sensor_analysis/windows.py <csv>`.
- **Possible improvement:** the BMI160 FIFO would give exact sample times and remove the board's loop jitter.

## Next

1. **Build the alignment into the app:**
   - window cross-correlation of |ω|
   - a running line fit for offset + drift
   - the tsuka resampled onto the tsuba's timeline
   - a loose-mount check
2. **Mount both sensors on a real shinai** and record real suburi.
5. **Later:**
   - build the alignment into the app
   - retune swing/strike detection on sensor data
   - the two-sensor shinai model (pivot, kensen path)
   - a `sensor` mode on the backend
   - "swing to identify" for first-time pairing
6. **Still pending, other work:**
   - the north island map art (Tsuba island, `art/newIslandMap.png`)
   - the stray `art/reference.png`
