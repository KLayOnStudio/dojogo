# Session Report: November 20–25, 2026
## Trajectory Tests, Security Finding, Tsuba Island Art, Swing Straightness

---

## Summary

- **Trajectory tests (breadboard):**
  - The 6-face calibration works.
  - Quick ~10 cm slides came out at ~11 cm.
  - Longer, rotating moves end 5–10 cm off.
- **The user's target:** a qualitative trajectory, where a few cm per swing is fine as long as errors don't accumulate.
- **Security, still open:** the production MySQL password is committed in the public GitHub repo.
- **User swing-data analysis:** planned, then put **on hold**.
- **Tsuba island** is in the app:
  - the user's art, drawn smaller with ocean around it
  - a bigger dock
  - the SHORE gate on the south tip, with the avatar walking up after landing
  - clearing stages reveals the next areas
  - a forest placeholder
- **Swing straightness works in Phone Only mode.** Straight, diagonal and twisted swings separate cleanly. It will drive the planned log-cutting stage.

Everything is committed locally on `hotaru-swing-minigame`. **Not pushed.**

| Commit | What |
|---|---|
| `58e321a`, `0de606a` | Trajectory script: two-pass stillness, `--cal`, stillness from the acceleration vector |
| `bf4da6a` | Tsuba island art (`tsubashimaSprite`) replaces the placeholder |
| `5575fdc` | Island drawn at 0.66 scale; positions as art pixels (`northPixel`) |
| `889295f` | Dock rocks 2× (8/3 pt/px); SHORE on the south tip; avatar walks up; torii colour options |
| `f8f059e` | DEBUG: export a session's motion as CSV from the report |
| `b997ad6` | Straightness analysis script + first phone-only test |
| `835312d` | Clearing stages reveals the next gates and the forest |

---

## 1. Trajectory (breadboard tests, Nov 20)

**Recordings:** `2026-11-20_105853` (6-face calibration) and `2026-11-20_111139` (moves).

**Script fixes:**
- Hand-held stillness counts.
- A loose first pass finds the calibration faces.
- Stillness is judged on the acceleration *vector*, so slides aren't cut short.
- `--cal` reuses a calibration from another recording.

**Results:**

| Move | Result |
|---|---|
| 1 s slides of ~10 cm | ~11 cm, right direction |
| Lift / return to start / pivot arcs (3–4 s, hand-held) | 5–10 cm off; arc shapes look right |

- **Two sensors vs one:** no clear verdict at 6 cm spacing.
- **User's accuracy target (saved to memory):** qualitative swing shape. A few cm per swing is fine; what matters is **no build-up across swings**.
- **Next:**
  - fixed-pivot model for arcs
  - gyro-scale check
  - swing-like moves at ~30 cm spacing (batteries or a longer cable)

## 2. Security: the production DB password is public (OPEN)

**The problem:** the repo `KLayOnStudio/dojogo` is **public**, and the real MySQL password is in:
- `dojogo-api/local.settings.json`
- `DEPLOY_GUIDE.md`
- `deploy.sh`

It has been there since commit `1e54c3b`.

**To do:**
1. **Reset the password** on the MySQL server `dojogo-mysql-us-west2`.
2. **Immediately set `DB_PASSWORD`** in the Function App `dojogo-api` (same resource group, `dojogo-rg`).
3. **Claude:** remove the password from the files (read it from an environment variable instead) and gitignore `local.settings.json`. **Ask first**, since `deploy.sh` is in the deploy path.
4. **Check the MySQL firewall.**

## 3. User swing analysis (ON HOLD)

- **Who:** the top 4 users **by most swings**. The user will hand over the results personally, and it may be built into the app later.
- **Plan when resumed:**
  - read-only from production (blob session JSON / `session_data`)
  - ~5 sessions × ~20 swings per user
  - kept local and out of the repo, users labeled A–D

## 4. Tsuba island

**Art:** `art/tsubashimaSprite.png`, 64×96 with a transparent sea, over the shared ocean.
- A round tsuba seen at a tilt, with the nakago-ana pool in the middle.
- **No dock is drawn,** so the dock pieces are placed in code.

**Scale:** the user wants water on the sides, so the island is drawn at `WorldLayout.northArtScale` = **0.66** (≈6 pt per art pixel) and not clipped.

**Positions** are pixels on the art via `WorldLayout.northPixel(u, v)`:

| Item | (u, v) |
|---|---|
| Dock rocks | (31, 72), at **8/3 pt/px** (user: 2× each way) |
| Kobune | (55, 76) |
| Offshore | (50, 85) |
| Mist | v 80 |
| Step ashore | (44, 63) |
| Avatar's spot after the walk | (46, 56) |
| Port light | (32, 64) |
| **SHORE** (101) | (33, 57), the green south tip |
| **North-west gate** (102, GROVE) | (17, 38) |
| **East gate** (103, PLAZA) | (51, 46) |
| **Forest** (log stage, placeholder) | (15, 53) |

**Behaviour:**
- **Landing / arriving:** the avatar steps ashore by the rocks, then walks up to the SHORE gate.
- **Reveal:**
  - clearing SHORE lights the north-west gate and the forest
  - clearing the north-west gate lights the east gate
  - fresh reveals fade in as pools of light
- **The forest** is code-drawn pixel pines; tapping it shows "FOREST · coming soon".

**Guides in `art/templates/north_island/`:**
- `tsubashima_placement.png`
- `torii_color_options.png` (white/navy, vermilion, stone, wood, black + red)
- `layout_proposal.png` (an earlier version, now superseded)

**Decisions:**
- **The bridge** over the pool is dropped for now.
- **The north rim** is reserved for a **bigger dock and ship** to the next island, deferred to a later update.
- **Torii colour** for this island: undecided.

## 5. Log stage and swing straightness

**The plan (user):**
- A special stage in the south-west forest.
- **Straight swings earn wooden logs** on top of hotaru. Logs → material for the bigger ship.
- **The background while swinging** is a log texture that **splits in two** on a straight cut. The cut shows the **actual swing angle** (the user's choice; it's computationally trivial).
  - Idea: exaggerate small angles ~1.5× and cap at ~35°.
- **It works in Phone Only mode** (the user's point): the phone turns with the hands. Needs a consistent two-hand grip.
- **The external sensor isn't available yet.**

**The metric** ([tools/sensor_analysis/straightness.py](tools/sensor_analysis/straightness.py)): per swing, the gyro is rotated into the world frame using the phone's attitude, then the main rotation axis is found by PCA.
- **tilt:** the axis's angle from horizontal (diagonal swing)
- **heading:** compared with the session's usual swing (across the centre)
- **twist:** the share of rotation off the main axis

**First test** (`dojogo_motion_2026-11-25_151407_phone.csv`, phone only, 100 Hz):

| Swings | Tilt | Twist |
|---|---|---|
| Straight (1–10) | 0.1–1.9° | 1–3% |
| Diagonal (11–15) | 11–15° | 2–5% |
| Twisted (16–21) | 16–21° | 11–33% |

**First thresholds:**
- **clean:** tilt < 5° and twist < 6%
- **slanted:** tilt ≥ 5°
- **splintered:** twist ≥ 8%

**Export:** a DEBUG-only **EXPORT MOTION CSV** button on the report screen (`SessionMotionExport`).

---

## Next

1. **Security fix** (section 2).
2. **The user checks on the phone:**
   - island size (0.66)
   - sprite sizes vs the island
   - the 2× rocks and the boat position
   - the walk-up after landing
   - the north-west gate and forest reveal, and the light-pool sizes
3. **Decide:**
   - the torii colour for Tsuba island
   - whether to rename GROVE / PLAZA
4. **Log stage:**
   - live straightness at swing end
   - the log background + cut animation (log art from the user, or placeholders)
   - logs as an item
5. **Later:**
   - the bigger dock/ship (logs)
   - the trajectory work (pivot model, 30 cm spacing)
   - the user swing analysis
   - the sensor in app sessions
6. **Housekeeping:** move `art/reference.png` out of `art/`, since the importer keeps picking it up.
