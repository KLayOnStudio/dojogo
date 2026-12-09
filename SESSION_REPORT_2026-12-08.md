# Session Report: December 8, 2026
## Tsuba Island Layout v3, the Stage Rule, and the Kangeiko Campaign


---

## Summary

All code is committed locally on `hotaru-swing-minigame` (latest `c8f3055`). **Not pushed.**

| Commit | What |
|---|---|
| `dbe05bd` | Waves: shore foam stays still (no gap at the shoreline); side-to-side lap only; rocks raised 3 px |
| `4df3d98`, `ce72580` | Locked shrines say why they can't open. Full message on the first shrine only; later shrines show it briefly after a failed tap |
| `a57ac76` | Kangeiko campaign SQL + streak-double scoring (backend) |
| `61f53aa` | Stages open with bottles and complete with swings; the previous stage must be completed; GROVE→RIDGE; rocks raised by their height; winter snowman icon |
| `c8f3055` | Layout v3: RIDGE and the east gate removed; forest below the volcano; campaign snowman on the island; snow builds up to Jan 5 |

**Yesterday's reminders are both done:** the rock position and the wave gap. They're waiting on the user's phone check.

## 1. Tsuba Island, Layout v3

**Stages: SHORE → VOLCANO** (RIDGE and the east gate were removed).

**The rule (user):** a stage **opens with bottles** (one candle = one bottle) and **completes with swings**. The previous stage must be **completed** before the next stage's candles can be lit.

| Stage | Open (bottles) | Complete (swings) |
|---|---|---|
| SHORE | 1 | 30 |
| VOLCANO | 10 | 250 |

**Layout:**
- **Land** at the south-west dock (rocks `northPixel(19, 57)`).
- **The campaign snowman** sits on the middle-west `(19, 49)`, reachable from SHORE.
- **The forest** sits right below the volcano `(24, 37)` and blocks the way up until 10 logs are cut in total (one tree becomes a stump per 3 logs).
- **Then the volcano.**

**Locked shrine message:**
- **SHORE** always explains why it can't open.
- **Later shrines** show it only briefly after a failed tap.

**Waves:** foam touching the land is kept still (`tools/split_island_waves.py`); the rest laps ±1 px side to side.

## 2. Kangeiko 寒稽古 Campaign

**Dates:** **Jan 5 – Jan 20, 2027** (16 days), from 小寒 Shōkan (寒の入り) to 大寒 Daikan (the coldest day).

**Scoring rule:** "**Train 3 days in a row and your swings count double.**"
- **Implementation:** `streak_double_score` in `dojogo-api/GetCampaignLeaderboard`, for campaigns starting 2027-01-01 or later. Earlier campaigns keep the old rule.
- **Tested:**

| Case | Score |
|---|---|
| 100 swings every day | 3000 |
| Example week | 1000 |
| 300 swings every other day | 2400 |
| One missed day | 2600 |

**SQL:** `migrations/011_kangeiko_campaign.sql`, for the user to run in Workbench. **The user should edit the description and prize first.**

**Icon (winter):** snow builds up by date: dusting (≥12 days) → mound (8–11) → ball (4–7) → body + head (1–3) → the full snowman from Jan 5. Placeholders from `tools/make_snowman_campaign.py`.

**Deploy:** the scoring change goes live only with a **backend deploy** (push to main). **Ask first.**

## 3. Disk Space

- **The internal disk is full.** Claude's 746 MB build cache was deleted, and builds now go to `/Volumes/Crucial_X10/Projects/Xcode/claude-dd`.
- **Not saved because of the disk:** this report in the repo, and the memory updates for today (layout v3, the campaign, the next-session reminder).

## Next

1. **User:** free up disk space. Then Claude moves this report into the repo and updates memory.
2. **Device checks:**
   - the waves
   - the rocks vs the avatar spot
   - the stage rule messages
   - the forest → volcano gating
   - the snowman campaign on the island (signed in)
3. **Campaign:**
   - the user edits the description and prize, then runs the SQL before Jan 5
   - the backend deploy (ask first)
4. **Release prep (end of year):**
   - testing pass
   - TestFlight
   - push/merge (ask first)
5. **Art when ready:** volcano, forest, rocks, log, snowman frames.
