# Session Report: November 18–19, 2026
## Shinai Trajectory From the Sensors: Feasibility and First Script

---

## Summary

- **The user's goal:** show a **reasonable, rough trajectory of the shinai**, treated as rigid with no bending, from the IMUs.
- **The two-sensor physics is confirmed on the Nov 16 recording.** The difference between the two sensors' accelerations alone puts the tsuka sensor **4.91 cm** from the tsuba sensor (the real spacing is 5 cm). The fit explains 98% of the difference, and both halves of the recording agree (4.87 / 4.94 cm). This also confirms the clock alignment is good enough for physics.
- **The trajectory script** is written: `tools/sensor_analysis/trajectory.py`. It's waiting for a test recording with still moments.

| Commit | What |
|---|---|
| `9695df2` | Trajectory script (calibration, moves, zero-velocity updates, one- vs two-sensor paths, fixed pivot, plots); `firmware/test_data/plots/` ignored |

Not pushed.

---

## Concepts Agreed With the User

**Bias**
- A constant error in a reading. The sensors read 1.023 g at rest instead of 1 g, and the gyro reads 0.1–0.35 °/s at rest.
- Double integration turns a 0.2 m/s² bias into **~10 cm after 1 s and ~10 m after 10 s**.
- Noise averages out; bias doesn't.

**Calibration**
- A 6-face calibration **once per sensor**. The app stores it per sensor ID; for a product, it's done at the factory and kept in the board's memory.
- **Every session, automatic correction with no user action.** The gyro bias and tilt are re-checked at still moments: kamae, the cue countdown, between swings.

**Stillness**
- Normal kamae is still enough. Starting thresholds: rotation under ~5–10 °/s, |a| within 2–5% of 1 g, for 0.5–1 s.
- Tremor and breathing sway average out. A slow, steady drift is guarded against: blend gently, reject jumps.
- Set the real thresholds later from a recording of a real kamae.

**Reset per swing (zero-velocity update)**
- The speed is zero at the kamae before and after each swing, so leftover speed at the end is drift and is removed across the swing.
- Each swing is measured in **its own frame**, so no position or heading accumulates across suburi.
- **Detection:** stillness, with the app's cue rhythm (zanshin/reset phase) saying when to look for it.
- **Fast suburi:** weaker resets at the moments the rotation passes through zero.
- **When unsure:** the swing is marked low confidence.

**Rigid shinai model**
- The path = one point's position (double integration with resets; drifts a few cm per swing) + orientation (gyro, accurate). Every other point follows from geometry, e.g. kensen = tsuba + direction × length.

**One vs two sensors (an honest correction made this session)**
- A rough trajectory needs **only one sensor**. With perfect sensors, one IMU determines the motion of every point of a rigid body.
- A second sensor mainly adds redundancy:
  - averaging
  - error and loose-mount checks
  - a cleaner measure of how fast the rotation changes
  - possibly a better pivot estimate, i.e. **wrist vs arm** and whether the left hand stays centred
- It doesn't remove the shared drift.
- **Wider spacing (~30 cm)** makes the two-sensor quantities ~6× cleaner and the pivot/kensen estimates much better. Keep both sensors on the stiff tsuka, not on the blade.
- **Plan:** build the one-sensor trajectory first, as the baseline every user gets. Compute the two-sensor version from the same recordings and **decide the second sensor's value from measured results.** This fits the rule: tsuba main, tsuka optional.

---

## The Script: `tools/sensor_analysis/trajectory.py <csv> [--tip 0.30]`

1. Aligns the tsuka clock to the tsuba clock (|ω| cross-correlation plus a drift line).
2. **Calibrates each accelerometer** (bias + scale per axis) when there are ≥ 4 still orientations; otherwise it fits a common scale only. Gyro bias comes from the still periods.
3. **Cuts the recording into moves** between still periods (≥ 0.4 s of stillness).
4. **Orientation:** gyro integration, with gentle tilt correction from gravity while still.
5. **Position per move, with zero-velocity updates,** three ways: tsuba-only, tsuka-only (moved to the tsuba point by geometry) and fused. **The gap between the two one-sensor paths is an error estimate** with no ground truth.
6. **Fixed-pivot fit** per move: the board point with ~zero world acceleration.
7. **Output:** a table per move, and PNGs (top + side view, the board every 0.1 s, a virtual tip) in `firmware/test_data/plots/<recording>/`.

**First run (Nov 16 file, few still moments):**
- The 36 s move drifted to hundreds of metres (expected).
- The 2–4 s moves came out sensible: the one-sensor paths agree within 3–9 cm.
- A fixed pivot explains ~90% of the motion (pivot ~12 cm off the board, likely the wrist).

---

## Next

1. **The user records the breadboard test,** with 2–3 s of stillness around every step:
   1. **6-face calibration,** ~3 s per face.
   2. **Ruler slide** 20 cm, then back.
   3. **Lift** ~15 cm, hold, put down.
   4. **Return to start** (trace the outline on paper first).
   5. **Fixed-pivot arc** (one end pressed against a book corner).
   - Moves should be brisk, 1–2 s each.
   - ~30 cm spacing on a stick if possible.
2. **Claude runs `trajectory.py`** and compares against the known answers: 20 cm, 15 cm, return to start, the pivot at the held end. One-sensor vs two-sensor error per move.
3. **Then:**
   - real shinai mounting and suburi recordings
   - kamae stillness thresholds
   - the alignment and trajectory inside the app
   - the decision on the second sensor
4. **Still pending, other work:**
   - the Tsuba island map art
   - the stray `art/reference.png`
