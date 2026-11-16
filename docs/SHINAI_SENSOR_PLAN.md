# Shinai Sensor Plan

**Status:** planning (Oct 23, 2026). Decisions below are agreed. The wire format (§5) is a proposal, to be finalized together with the controller sketch.

---

## 1. Goal

Let DojoGo use an IMU mounted on the shinai instead of the phone's own sensors. Optionally, add a second IMU to get a better picture of the shinai's motion: orientation, pivot, and the kensen path relative to the hands. The data format must also work later for Android phones and other IMU devices.

## 2. Decisions

| Topic | Decision |
|---|---|
| Hardware | **One controller** (Seeed XIAO nRF52840 Sense) reading **two IMUs over a wire**: the main IMU at the **tsuba** and an optional second IMU at the **bottom of the tsuka**, ~30 cm apart. The main IMU alone must always work. |
| Why one controller | One clock for both IMUs, so timing between them is exact (≈0.3–0.6 ms, constant and correctable). No sync logic in the app, one battery, one BLE connection. The wire along the tsuka is a packaging problem to solve with design. The first prototype already had one. |
| Also being tested | **Two controllers, one IMU each** (app aligns their clocks by matching gyro rotation per swing, ≈0.1–0.3 ms), and **phone + one external IMU** (the phone mounted on the shinai is one sensor and keeps its screen for live feedback; same alignment method). |
| Later options (kept open) | Two wireless controllers (phone connects to both, app aligns them), or the main controller relaying the second over its own BLE link with radio-level sync (~10 µs, needs Nordic SDK-level firmware). The data format does not change between these. |
| What the sketch sends | **Raw readings + controller timestamps + sequence numbers.** All processing happens on the phone (units, orientation, gravity, two-sensor physics), so it can improve with app updates and every device looks the same to the app. |
| Ranges | **±16 g, ±2000 °/s.** The original test sketch's ±2 g clips during a swing. |
| Rate | **200 Hz** to start; 400 Hz is possible if the strike peak needs more detail. |
| Mounting | The main IMU should be rigid with the **shaft** (just behind the tsuba), not only on the tsuba, which can twist and rattle on the tsuba-dome. Attachment method is TBD. |

## 2b. Current test setup (Nov 16, 2026)

- **Two controllers, one BMI160 each,** running the KendoIMU test sketch (26-byte packets, ±2 g for now).
- **The role comes from the advertised name:**
  - **`KendoIMU` = TSUBA, the main sensor.** It's required for sensor sessions, and swing/strike detection runs on it.
  - **`KendoIMU_tsuka` = TSUKA, optional.** It adds detail for trajectory reconstruction.
- **One or two sensors:** the app decides from what's connected when the session starts (`sessionRoles`). If the tsuka drops mid-session, the session continues on the tsuba.
- **Firmware:** `firmware/kendoIMU/kendoIMU.ino`, one sketch for both controllers (`SENSOR_ROLE`).
  - It advertises `KendoIMU_<role>_<last 4 hex of BT address>`, e.g. `KendoIMU_tsuba_3F2A`, so each device has a fixed ID to put on a sticker. The old plain `KendoIMU` still counts as the tsuba.
  - ±16 g, an exact 200 Hz grid, and it only streams while connected.
- **Accel range:** the app measures it from gravity in the first ~0.3 s (16384 counts per g at ±2 g, 2048 at ±16 g), so the packet doesn't need to carry it.
- **Raw recording:** both streams are saved as CSV to `Documents/sensor_recordings/`:
  - columns: role, device µs, phone arrival ns, raw counts, BMI160 sensor time, temperature
  - shared from the sensor test screen
- **Tested Nov 16:** two controllers deliver a full 200 samples/s each with batching.
  - Cross-correlating |ω| over windows of motion aligns their clocks to **±0.3 ms** (IMU measuring at 1600 Hz, read at 200 Hz).
  - The drift is 11–30 ppm and varies per run, so the alignment must keep updating.
  - Details: `SESSION_REPORT_2026-11-16.md`. Script: `tools/sensor_analysis/windows.py`.
- **Not built yet:**
  - the alignment inside the app
  - the two-sensor shinai model

## 3. Architecture

```
 IMU @ tsuba ─┐  I2C (0x68)
              ├── XIAO controller ──BLE──▶ app: decoder ──▶ preprocessor ──▶ shinai state ──▶ swing/strike detection,
 IMU @ tsuka ─┘  I2C (0x69)    one clock                (per device)    (shared)        (1 or 2 sensors)     effects, upload

 iPhone CoreMotion ───────────────────────────────▶ decoder ──▶ preprocessor ──▶ … (a "device with one sensor")
 Android / other IMUs (later) ────────────────────▶ decoder ──▶ …
```

- **Decoder (one per device type):** packet → samples with sensor role, controller timestamp, and SI units (m/s², rad/s).
- **Preprocessor (shared):**
  - maps controller time onto the phone clock
  - applies each IMU's mounting rotation
  - estimates orientation and gravity (6-axis fusion, trusting the accelerometer only near 1 g)
- **Shinai state (shared):** one motion model of the shinai, built from 1 or 2 sensors. Detection and effects read this, so they work the same with either count.

## 4. Timing

- **Between the two IMUs:** they share the controller's clock. The only error is the read skew (second IMU read ~0.35 ms after the first at 400 kHz I2C), which is constant and corrected in the app. IMU output rates are set well above the read rate (e.g. 1600 Hz) so readings are at most ~0.6 ms old. The BMI160 FIFO and sensor time can remove even that if needed.
- **Controller → phone clock:** each sample keeps the controller's timestamp, so spacing is exact. The offset to the phone clock comes from the fastest-arriving packets, with slow drift tracking. A few ms of error here is fine: it only shifts the whole session, not one sensor against the other.
- **Why the sample rate doesn't fix BLE timing:** BLE only transmits at scheduled connection events (every ~15 ms on iOS, each device on its own schedule). That adds 0–15 ms of variable delay no matter how often we sample. That's the reason for one controller.

## 5. Wire format proposal: DojoGo Sensor Protocol v1

Little-endian. One BLE service with three characteristics: **Data** (notify), **Info** (read), **Control** (write). UUIDs to be fixed with the sketch.

### Data packet
```
header (10 bytes)
  u8   version            = 1
  u8   sensor mask        bit0 = tsuba IMU, bit1 = tsuka IMU
  u16  packet sequence    +1 per packet; gaps = dropped packets
  u32  t0                 controller µs at the first sample
  u8   sample count N
  u8   reserved / status  (e.g. clipping flags)
samples (N ×)
  u16  dt                 µs since t0, when the first IMU was read
  for each sensor in mask (tsuba first):
    i16 ×3  gyro x, y, z  raw counts
    i16 ×3  accel x, y, z raw counts, gravity included
```
- **Size:** one sensor = 14 bytes/sample; two sensors = 26 bytes/sample. With two sensors, N = 6 → 166 bytes per packet, which fits iOS's usual MTU (185). At 200 Hz that's ~33 packets/s.

### Info (read)
- protocol and firmware version
- for each sensor: role, model id, accel/gyro scale (counts per g, counts per °/s), whether it was found
- sample rate, samples per packet
- **read skew:** µs between the two IMU reads
- battery level (or a separate standard Battery Service)

### Control (write)
- set samples per packet (fit to the negotiated MTU)
- optional: rate, ranges, start/stop

## 6. App side

1. **Bluetooth:** scan, connect, remember the device and reconnect. Show a test screen with rate, dropped and truncated packets, live values, a |ω| trace, and a live strike tester.
2. **Sensor option:** "Shinai Sensor" appears in the sensor picker, and a session records from it instead of the phone. **Mid-session disconnect: TBD** (pause, or fall back to the phone).
3. **Calibration:**
   - The distance between the IMUs is entered by the user (≈30 cm).
   - The relative orientation of the two IMUs and the shinai axis are estimated from motion (gyros must agree on a rigid shinai).
   - If the sensors disagree more than a rigid shinai allows, warn about a loose mount and fall back to the main IMU.
4. **Shinai motion model (two IMUs):**
   - **Rotation:** combined angular velocity.
   - **Angular acceleration and pivot point:** from the accelerometer difference (`a_tsuba − a_tsuka = α×r + ω×(ω×r)`).
   - **Kensen path relative to the hands:** from the shinai's geometry.
   - **Smoothing:** filtered for the trajectory; raw kept for strike detection.
   - **Known limit:** absolute position still drifts. It's reset at rest moments (kamae, zanshin).
5. **Detection:** swing and strike detection move onto the shinai state and get retuned with recorded swings (the phone-based thresholds won't transfer).

## 7. Data and backend

- **Canonical sample:** SI units, phone-clock timestamps, **gravity-included acceleration as the primary signal** (derived values on top), tagged with **sensor role**.
- **Session metadata:** for each sensor, role, model, position along the shinai, rate and ranges, plus source (`ios_coremotion`, `dojogo_ble_v1`, …).
- **Fix needed:** `IMU_PARQUET_SCHEMA.md` says `ax/ay/az` include gravity, but the app has been uploading gravity-removed values there. Resolve this before multi-device data accumulates.
- **Backend:**
  - accept a `sensor` mode (today the DB enum only allows `mount`, `phone`, `other`, and others are saved as `phone`)
  - store the metadata above
  - expect ~2–4× the data volume (200 Hz, up to two sensors)

## 8. Phases

1. **Sketch + receiver, main IMU only.** The sketch streams the v1 format and the app receives it on the test screen.
2. **Sessions on the sensor.** "Shinai Sensor" mode works end to end; record swings; retune strike and swing detection.
3. **Second IMU.** Calibration, loose-mount check, two-sensor shinai model, kensen path.
4. **Storage and backend.** Canonical format fixes, metadata, `sensor` mode, written spec for other devices.
5. **Later, if needed:** two wireless controllers or relay firmware, using the same format.

## 9. Open questions

1. **Trajectory goal:** what to show or measure first. For example, kensen path, hasuji (blade angle), swing size, strike point, or wrist vs arm.
2. **IMU choice:** BMI160 at both ends, or the XIAO Sense's onboard IMU (LSM6DS3TR-C, I2C 0x6A) at the tsuba plus a BMI160 at the tsuka? Mixing models means calibrating two sensor types.
3. **Power:** battery size and placement; whether to show battery level in the app.
4. **Mid-session disconnect behavior.**
5. **Wire routing and attachment** on the tsuka, and mounting on the shaft.
