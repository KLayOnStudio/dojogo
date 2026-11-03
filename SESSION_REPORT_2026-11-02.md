# Session Report: November 2, 2026
## North Island, First Stage: SHORE

---

## Summary

- **The voyage works.** The user re-tested on the phone. The earlier "boat and avatar disappear" was from a build made before `a190ff6`. The art still needs tuning, but the sequence is good.
- **SHORE, the north island's first stage, is playable end to end:**
  - enter the stage close up
  - light its candle with a bottle from NIMOTSU
  - unroll the scroll
  - HAJIME
- **Stages on the new island clear by hotaru (consistency), not swing counts.** SHORE = gather 5 hotaru.

Everything is committed locally on branch `hotaru-swing-minigame`. It is **not pushed**.

| Commit | What |
|---|---|
| `e7f02b6` | First pass: SHORE's candle costs 1 bottle; shrine close-up ported from the `a47f98d` prototype |
| `5d2f322` | Rework: enter every north stage close up, ✕ back, glowing scroll with goals + HAJIME, hotaru goals |
| `cdf7cb9` | Light the candle from NIMOTSU with an icon-only ✓/✕ bottle question |

Each step was checked in the iOS simulator with screenshots and video, using new debug launch options.

---

## Design Decisions (the user's)

**Entering a stage:**
- Tapping any north island gate opens its close-up screen, lit or not.
- A ✕ in the corner goes back to the map.

**Locked stage:**
- The dark torii and an unlit candle. The requirement is shown as icons: full bottle → candle ×1.
- **Bottles are used from NIMOTSU**, like the shimenawa at the mist:
  - NIMOTSU stays visible in the nav bar and glows while the candle can be lit.
  - Tapping the candle only points to NIMOTSU.
  - In the bag, tapping a full bottle shows **bottle → candle ✓ ✕**. ✓ flies the bottle from the NIMOTSU icon to the candle.
- **Without a full bottle:** the requirement's bottle is dim, and tapping the candle shakes it and shows one line: *"Train to fill a bottle of hotaru."* A partly filled bottle in the bag shakes when tapped.

**Lit stage:**
- A rolled scroll appears and glows.
- Tapping it unrolls the instructions. **HAJIME is on the scroll.**
- The scroll reads:
  > **SHORE · First light**
  > Steady cues, every 2 s
  > 3 clean strikes in a row = 1 hotaru
  > Gather hotaru here `0 / 5`
  > **[ HAJIME! ]**

**Text:** as little as possible, but easy to follow.

**Clear condition:**
- Hotaru *formed* at the stage, caught or not, add up across sessions.
- **SHORE = 5 hotaru** (15 swings if done right).
- The first stage has one requirement type. A swing minimum may come on later stages.

**Art:** all visuals are placeholders. The user will draw the pixel art later.

---

## What Changed

| Area | Change |
|---|---|
| `Stage.swift` | `candlesRequired`, `goals: [Goal]` (`.hotaru(n)`, `.swings(n)`). The home island is unaffected. |
| `Island.swift` | `isLit`, `canLightCandles` (in island order), goal progress helpers. Candles: SHORE 1, GROVE 3, PLAZA 3. Goals: SHORE `[.hotaru(5)]`; GROVE and PLAZA are placeholders. |
| `LocalStorageService` | `lit_candles_` and `stage_hotaru_` per user (`lightCandle` spends 6 hotaru = 1 bottle). Both are cleared by sign-out and by the NIMOTSU long-press reset. |
| `ActionView` | At session end, adds the hotaru formed (`cueManager.hotaruTrigger`) to the stage's total. |
| `World/ShrineFocusView.swift` | The stage close-up: candles, price row, bottle flight from NIMOTSU, gate lighting, `StageScroll`. |
| `World/ItemBagView.swift` | Full bottles usable while a candle waits; ✓/✕ question pinned to the sheet's bottom; shared `BottleIcon`. |
| `MainMapView` | North gates open the close-up and show hotaru progress (`2/5`). The nav bar sits above the close-up and the top bar hides. NIMOTSU glows (`candlePromptActive`). |
| `StageNodeView` | Dark-shrine look with candle pips; `goalProgress` / `progressText` replace swing counts on north gates. |

**Backend:** sessions at stage 101 save fine. `CreateSession` accepts any `stageId`.

### Debug launch options (new)

| Argument | Effect |
|---|---|
| `-autoShrine` | Enter SHORE 4 s after landing (with `-autoLand`) |
| `-autoCandle` | Tap the candle, then light it as if ✓ was tapped in NIMOTSU |
| `-autoScroll` | Unroll the scroll once the gate is lit |
| `-autoBag` | Open NIMOTSU on the stage screen |
| `-autoAskBottle` | Show the bottle question in the bag |

Example: `xcrun simctl launch … studio.klayon.dojogo -autoGuest -worldDebug -autoSail -autoLand -autoShrine -autoCandle -autoScroll`

---

## Not Verified Yet (phone)

- **Hotaru progress after a real session.** Play one SHORE session, then check the gate (`n/5`) and the scroll.
- **The real ✓ tap** in NIMOTSU, and the **NIMOTSU glow** on the stage screen. In the simulator, lighting was triggered by a debug option.

---

## Next Steps

1. **Phone test** of the above. Reset with a NIMOTSU long-press, then sail and land.
2. **Placeholder sprites for code-drawn art:** the stage-screen candle (lit/unlit) and the scroll (rolled, paper, rollers) are still drawn in SwiftUI. Generate them with `tools/make_sprites.swift` so the user can swap in PNGs. Keep flicker, glow and unroll in code.
3. **Decide what clearing SHORE does.** Right now it only marks the gate ✓. One idea: light the path to GROVE.
4. **GROVE and PLAZA:** goals, candles, lighting their areas.
5. **Small polish:**
   - the pixel font's `5` reads like `S`
   - the map shows faintly through the close-up's 0.9 black
6. **Later:**
   - backend sync of hotaru, candles, stage hotaru and world progress (before release and the Android port)
   - rewrite the repo's wrong `CLAUDE.md` template
