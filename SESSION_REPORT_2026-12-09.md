# Session Report: December 9, 2026
## Island Fixes, the Campaign Page, the Kangeiko Backend Deploy, and Release Planning

---

## Summary

- **The app** is committed locally on `hotaru-swing-minigame` (latest `dc443d9`). **Not pushed.**
- **The backend leaderboard change** was deployed to production: pushed to main as `d5e625e`, with the user's OK.
- **The disk filled up mid-session.** The user deleted a simulator, leaving ~8 GB free. Builds now go to the external drive (`/Volumes/Crucial_X10/Projects/Xcode/claude-dd`).

| Commit | What |
|---|---|
| `79c3703` | Shimenawa rocks back in the surf; the **rock pile** east of SHORE raised instead; waves up/down; forest middle path + its goal on the scroll; avatar right of the snowman; campaign page picture = map icon |
| `f4764a1` | Campaign page for the new rule: rules sheet "3 days in a row → swings ×2" with an example week; STREAK column = current streak + ×2 badge |
| `e0ce7d4` | Kangeiko description |
| `6b0c1a7` | Waves only rise and return; **east gate (PLAZA, 103) back** as stage 3; forest cuts the left-front tree then the top-middle; **broken boat** placeholder off the NE shore |
| `0b13b10` | **Fix:** the volcano couldn't be tapped (its placeholder ignored touches inside its button) |
| `dc443d9` | The volcano opens with 10 bottles **without completing SHORE first** |

---

## Tsuba Island Now

| Stage | Open | Complete | Reachable |
|---|---|---|---|
| SHORE (101) | 1 bottle | 30 swings | from landing |
| VOLCANO (105) | 10 bottles (no prerequisite) | 250 swings | after the forest path (10 logs cut) |
| PLAZA, east (103) | 12 bottles, volcano completed | 300 swings | after the forest path |
| Forest (log stage) | always open | — (logs; 10 cut clears the path) | from landing |

- **Campaign snowman:** middle-west, reachable from landing (signed-in only).
- **Broken boat:** off the NE shore. Tapping it shows "With enough wood, it might sail again" (the future ship-from-logs).
- **Waves:** rise 1 px and return. Shore foam stays still.
- **Forest stumps:** the left-front tree at 5 logs, the top-middle at 10.

**Open design notes (user):**
- **The volcano** should become "a little special" later.
- **The east gate name** is TBD (still PLAZA).
- **Unclear, ask next time:** the user said "we should require some hotaru bottles for the 4…". Possibly bottles to enter the forest? Clarify before doing anything.

## Kangeiko Campaign

- **Backend scoring is LIVE** (`d5e625e`): streak-double for campaigns from 2027, plus each player's `currentStreak`.
  - Deploy method: only `GetCampaignLeaderboard` was copied onto main from a temp worktree, not a branch merge.
  - The main workflow succeeded. The live API is healthy (TestHealth 200; the leaderboard returns 401 without login, as expected).
- **The app campaign page** shows the new rule and the ×2 badge (ships with the app update).
- **The SQL** (`migrations/011_kangeiko_campaign.sql`, description done) is **not run yet**, so the server still shows the old sakura campaign.
  - Running now: early sign-ups, but users on the old app see the old formula box under the new rules.
  - Running at release: no mismatch.
  - **The user is deciding.** Claude leans slightly to running now.
- **Old campaigns stay in the database** (marked inactive = archived). A "past campaigns" view can come later.

## Open: the Duplicate Deploy Workflow

`.github/workflows/deploy-api.yml` (publish-profile login) fails on every push; `main_dojogo-api.yml` (Azure OIDC) does the real deploy. Proposed: delete the duplicate. **The user wants to revisit this later**, explained simply.

---

## Release Plan (target: submit ~Dec 19–20; App Store Connect usually pauses ~Dec 23–27)

**Must do:**
1. **Hide the "Shinai Sensor" option** (the sensor isn't available; avoids Bluetooth review questions). **Claude**
2. **Full new-user playthrough on the phone,** plus this week's checks. **User**
3. **Balance:** volcano 10 bottles (60 hotaru ≈ 180 clean strikes), east gate 12. **User decides**
4. **Verify the custom avatar** on a signed-in account (save + seen by others). **User**
5. **Version bump** 1.0.1 → 1.1.0 (build 4). **Claude**
6. **Merge to main** (backend already live, so this adds only code). **Ask first.**
7. **Archive → TestFlight → review,** with "What's New" text (Claude can draft). **User**
8. **Run the Kangeiko SQL** (now or at release).

**Art (placeholders now):**
- **Needed:**
  - snowman frames (4 build-up stages × 5, the snowman × 5, the hop × 3, 128×128)
  - volcano
  - forest pines + stumps
  - log icon (32×32)
  - log background
- **Nice to have:**
  - **dock rocks redraw** (simpler, matching the island style; the user plans this)
  - rock pile
  - broken boat
  - candle
  - torii colour
  - more hair styles

**Known limits:**
- **Progress is on the phone only** (hotaru, logs, bottles, island), so a reinstall resets it.
- **The prod DB password** is still in the public repo (deferred by the user).
