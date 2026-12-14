# SkyCadet QA: combined issue list
Four QA agents played the game to the end:
- QA1: Flight School
- QA2: missions and challenges
- QA3: free flight and abuse testing
- QA4: menus and UI

Reports are in qa/*; logs and screenshots are in each agent's subfolder.

## Fix status (December 2026, commits 66eb526, 1419aaf and the commit that adds this section)
- **Fixed and re-tested:**
  - all 4 blockers (B1–B4);
  - all major issues (M1–M9, T1–T3, U1–U3);
  - every minor item except the two listed under "Still open";
  - the polish items except the ones listed under "Still open".
- **How it was re-tested:** a new play-through round on the final code. Every run below finished with RESULT OK:
  - **Missions:** M1–M10 in their default plane, each gate to gate and secured cold & dark with no penalties. Also M6 in the Heavy 350.
  - **High traffic:** M1, M7 and M8 (T72), including the Gull Island taxi case.
  - **Go-arounds and failures:**
    - a go-around at 300 ft;
    - the surprise go-around;
    - the surprise engine failure;
    - C3 (engine cut at V1);
    - the daily challenge.
  - **Lessons:**
    - all 20 lessons in the SC-320;
    - S1/S2/S4/S6/S7/E2/E4 in the T72;
    - S4 and E2 with a slow, hesitant pilot;
    - L1/L2/L4/L6 using only DO IT FOR ME.
  - **Free flight and abuse:**
    - far too high on final (new circuit, then land);
    - fuel cut in flight (relight);
    - stall;
    - full bank held for 30 s (the bank limit and spiral-dive protection recover it);
    - SC-350 to Gull Island at sunset;
    - SC-320 at Gull Island (sent to SKC);
    - night + rain + high traffic flown like a real player (it used to land 2 km beside the runway after an ATC go-around; now it goes around, flies the circuit and lands).
  - **Expected FAIL:** the "gear held up" abuse ends in a gear-up landing on purpose. The GEAR warnings sound, and the accident report says "Gear-up landing".
  - **Unit tests:** `test_qa_fixes` was added (7 checks). The menu, crash, landing-guide and Full Pilot tests pass, and so does the full CI suite.
- **Still open (low impact):**
  - E1 still lands 11–16 m off the centreline; the lesson completes.
  - The highlight arrow can still cover a word of text.
  - Some lessons have long passive waits; the 4x time button helps.
  - TCAS sense doesn't yet use the intruder's vertical speed.

## Blockers
- **B1. A go-around never ends.**
  - Effect: a crash loop.
    - The go-around exit needs AGL > 1500, which equals the level-off height.
    - The coach repeats "Go around!" forever.
    - r_overspeed tells you to set idle and nothing tells you to add thrust back, which leads to a stall, then gear-up.
    - A late ATC go-around at 31 ft crashes: the flare helper holds idle and the FD banks toward XWIND.
    - E2 step 5 accepts idle as "CL".
  - Where: flight.gd:1014, :1930, :2130, :524; atc.gd:174; coach s_ga_*; lessons.json:1599.
  - Found by: QA2#1, QA3#1, QA1#4.
- **B2. The "Surprises" go-around fires on the takeoff roll.**
  - Effect: soft-lock or belly landing.
  - Where: flight.gd:1146.
  - Found by: QA2#2.
- **B3. S4 Speed Control can't be finished in the SC-T72.**
  - Cause: the target is 235–265 kt but VMO is 250. The thrust mark is also wrong for the SC-320, and the lesson has no DO-IT.
  - Found by: QA1#1, QA3#7.
- **B4. E2 in the SC-T72 soft-locks after the go-around.**
  - Cause: the easy-stick slow guard (142 kt) is above the helper speed (140 kt), so the stick can't climb.
  - Where: flight.gd:1242/1331.
  - Found by: QA1#2.

## Major: flying, coaching and scoring
- **M1. No "add thrust" prompt after the coach's "THRUST idle".**
  - Applies in lessons and on approach with A/THR off; ends in a stall and crash.
  - Where: s_thrust_back is filtered in lessons and excluded in landing_phase; speed_helper_off latches.
  - L4 also busts the flap-5 placard at TOGA to 800 ft and advises idle at 175 ft AGL.
  - Found by: QA1#3/#5, QA3#2.
- **M2. Autothrust at full power on one engine is read as a pilot TOGA, which triggers an automatic go-around.**
  - Where: flight.gd:1007.
  - Found by: QA2#3.
- **M3. Approach set-up starts about 45 km early on SKC/GUL arrivals.**
  - Gear and flaps come out at 9,000 ft. The landing guide shows "8000 ft HIGH".
  - Cause: straight-line distance on downwind/base routes.
  - Review scores (Join Route and Line Up) punish obedient flights.
  - Found by: QA2#4/#7.
- **M4. "Keep straight" hides "Rotate NOW", so rotation comes 40–67 kt late.**
  - Costs a flap placard penalty in the SC-350 on M6.
  - Found by: QA2#5.
- **M5. Engine failure handling.**
  - After a failure the coach says "let go" near the ground, the plane sinks and TERRAIN sounds.
  - There is no engine-failure coach step.
  - Engines cut with the fuel levers in flight give no warning.
  - Found by: QA2#6, QA3#10.
- **M6. Autopilot approach arriving high: the glideslope never captures and the plane flies past the runway forever.**
  - Found by: QA3#3.
- **M7. DO IT FOR ME is offered only once per step.**
  - Multi-action steps stall: L1 step 15, L2 step 10, L3 taxi.
  - Where: flight.gd:1688.
  - Found by: QA1#6.
- **M8. Unfair lesson penalties and spawns.**
  - L2: a slow beginner gets −15 "taxied without clearance", because PARK BRK only comes at the end.
  - S7 in the SC-T72 spawns at 200 kt with flaps 1 (limit 185).
  - Found by: QA1#7/#9.
- **M9. The debrief landing replay never shows the landing.**
  - The 90 s buffer scrolls past touchdown during taxi-in and shutdown.
  - Where: recorder.gd:66-72.
  - Found by: QA3#4.

## Major: traffic
- **T1. With High traffic, AI taxi traffic runs into the waiting player; the report blames the player.**
  - Includes a deadlock at GUL.
  - Found by: QA3#5, QA2#8.
- **T2. Mid-air collision: an AI go-around climbs into the player after a TCAS CLIMB.**
  - Found by: QA3#6.
- **T3. The L6 "just watch" lesson gets TCAS RAs, and DO-IT on the RA disengages the AP, leading to terrain.**
  - Found by: QA1#8.

## Major: app and UI
- **U1. The menu's right panel runs off-screen once the rank line grows.**
  - Affects Settings, Logbook and Free Flight; the left column has no fixed width.
  - Found by: QA4#1.
- **U2. The Android back button quits the app, even mid-flight.**
  - Cause: no go-back handling, and quit_on_go_back is left at its default.
  - Found by: QA4#2, QA3.
- **U3. The ATC subtitle strip covers the landing guide card on final.**
  - Found by: QA4#3.

## Minor
- Max G is inflated: 1.6–2.5 G on smooth landings. (QA2#12, QA3#12)
- Crash reports call every in-flight impact a "hard landing" and add procedure penalties. A ditching is reported as a gear-up landing. (QA3#9)
- Invisible hills beyond the rendered map, and no warning at the map edge. (QA3#8)
- Normal assist has no bank limit. (QA3#11)
- The engine_out badge can never be awarded. (QA2#9)
- Daily challenge:
  - its weather and time override the challenge (a night challenge runs at 16:30);
  - replays give double XP. (QA2#10, QA4#6)
- Gate parking: the plane creeps and shows a PARK BRAKE caution. (QA2#11)
- A failed challenge still shows 100/100 and "textbook". (QA2#13)
- Text and control names:
  - T72 lessons say THRUST/TOGA/CL/stick;
  - "drag DOWN" ignores inverted pitch;
  - ATC and coach lines contradict each other;
  - "Wind 080 Degrees" capitalisation. (QA1#10/#11, QA2#14/#15)
- Coach actions hard-code speeds (180/200/245/250), which are wrong for the T72. (QA3, from code)
- Reset progress: no confirmation, and it keeps flights, hours, landings and reviews. (QA4#4)
- A free player can fly the SC-320 at Gull Island. (QA4#5)
- Free-tier text points to paid things; the 🔒 glyph renders as a box. (QA4#7/#8)
- Duplicate "FLYING SCHOOL" headers in the lesson list. (QA4#9)
- E1 lands 11–16 m off the centreline. (QA1#13)
- S2/S6: the climb rate from the gesture doesn't match the text; Normal assist triggers "Diving!" warnings. (QA1#12)

## Polish
- HUD overlaps:
  - the highlight arrow covers text;
  - a callout shows above the accident report;
  - "Start2 / 27" spacing;
  - "SKC → SKC";
  - the pause menu is full height.
- Long passive waits of 150–300 s in some lessons.
- ATC chatter and an irrelevant route on the map during Flying School climbs.
- M9 never gets high.
- Pause toggles while the debrief is open.
- Mission cards show the wrong passenger count for the chosen plane.

---

# Coverage: what has been tested so far
These are the important areas tested to date, across the four QA play-throughs (December 2026) and the earlier play-test and fix rounds. Unless an issue above says otherwise, each one works.

## Flight School (QA1)
- **All 20 lessons** pass with 3 stars when an obedient pilot plays them in the SC-320, at both Beginner and Normal assist:
  - L1–L8;
  - S1–S8, the Flying School;
  - E1–E4: circuit, go-around, engine failure, crosswind.
- **School and emergency lessons** also pass in the SC-190 and SC-350. In the SC-T72 they pass except S4 and E2.
- **Coach text and highlights:**
  - no unresolved `{tokens}` in about 150 runs;
  - every highlight points to a real control;
  - no steps complete out of order.
- **Sloppy pilots recover:**
  - let go of the stick;
  - late flare, which costs a fair 2 stars;
  - late rotate;
  - Normal and Pro assist on E3, L7 and E4.
- **Progress:**
  - stars are saved, keeping the best;
  - lesson unlock chain;
  - XP adds up;
  - school lessons open after L4.

## Passenger flights and challenges (QA2)
- **All 10 missions in their default plane:** RESULT OK. Each flight is gate to gate, secured cold and dark, with no penalties, score 100 and 3 stars.
  - Touchdowns −122 to −312 fpm.
  - 0–5 m from the centre line.
  - 374–506 m past the threshold.
- **Each mission in a second plane:** OK, apart from M6 in the SC-350.
- **Full chain:**
  - clearance, pushback, start, taxi, hold-short queue;
  - takeoff, climb, autopilot cruise, descent, ILS, landing;
  - rollout, taxi-in, parking, 12-item shutdown;
  - debrief with the +5 secured bonus.
- **Progress:**
  - XP, logbook, stars, reviews, badges, flight and landing counters;
  - mission unlock chain (M2 → M6; M7–M10 after M1).
- **Challenges:** C2–C7 achieved in several planes. The daily challenge pays double XP and awards the Daily Flyer badge.
- **Bad-pilot cases handled sensibly:**
  - gear down at 150 ft: firm landing;
  - gear down at 40 ft: gear-up crash with an accident report;
  - floating long: gets the "you floated" tip;
  - ignoring a C4 go-around: NOT MET.
- **High traffic:** M1–M4 and M8 clean; hold-short spacing and runway queues correct. No false overspeed, hard-landing, TCAS or belt penalties in 19 obedient runs.

## Free flight and robustness (QA3)
- **Planes and starts:** 4 planes × 5 starts (gate cold, gate with engines running, runway, approach, final) are 20/20 OK, each through to SECURED.
- **Conditions:** 16 combinations of airport (SKC, HBF, GUL), time (day, sunset, night), weather (clear, rain, low cloud, crosswind) and traffic levels 0–2.
- **Abuse that completed cleanly:**
  - stall recovery at Pro and Beginner;
  - Pro dive;
  - single-engine failure at 1600 ft;
  - battery off in flight for 60 s;
  - rapid AP and A/THR toggling;
  - rewind every 15 s;
  - crash followed by rewind.
- **Expected crashes** (gear-up, mid-air, ground collision) produce correct accident reports.
- **Pause and sim rate:** pause freezes everything, including the crash slow-motion. Sim rate drops to ×1 below 1500 ft.
- **Cameras:** cockpit, wide, orbit and top views at extreme pitch show no NaN.
- **Long session:** 6700 s at ×8 ran to fuel exhaustion without a NaN.
- **Physics:** no NaN or INF and no falling through the ground in any run.
- **Console:** no script errors or warnings in any run.
- **Speed limits:** the per-plane gear and flap limits match across aircraft.json, the coach, the landing guide and the flight model.

## Menus, UI, free tier and settings (QA4)
- **Screen sizes:** every menu page renders correctly at 1920×1080, 2400×1080 (phone) and 1600×1200 (tablet), in both the free and paid tiers, with a fresh profile.
- **Touch scrolling:**
  - dragging from cards and buttons scrolls;
  - a flick glides on;
  - the slider drags without scrolling;
  - the scrollbar can be grabbed;
  - the mouse wheel works;
  - a tap during a glide stops it;
  - option taps keep the scroll position.

  These are also covered by the unit test `test_menu_scroll`.
- **Free tier:**
  - every locked lesson, mission, challenge, plane, time and weather leads to the shop;
  - lessons and missions started directly are gated, and so are the debrief "Next Lesson" and the accident "Practise" buttons;
  - the daily challenge stays free;
  - stale paid choices are reset;
  - the debug test unlock and restore work.
- **Settings:**
  - all 30 keys survive a save and restart;
  - every in-flight setting takes effect live;
  - left-handed mode mirrors the panel.
- **HUD screens checked at 1920 and wide sizes:** gate brief, coach, checklist, overhead, pause, debriefs, lesson complete, accident report.

## Earlier rounds (already fixed and covered by tests)
- **Monetisation:**
  - Full Pilot unlock, Store autoload, shop page;
  - Google Play Billing plugin 2.0.0;
  - CI builds the debug APK and a signed Google Play AAB.
- **Menu touch scrolling fixed (v4.11):** drag from anywhere, glide after a flick, lighter backdrop, wider scrollbar.
- **Landing guide card** on every non-lesson approach.
- **Per-plane approach speeds:** appr_kt, flaps_up_kt, flap_next_kt.
- **A/THR speed protection,** traffic spacing on final, and E3 keep-straight.
- **Shutdown:** park, shut down and secure after every flight (L8 lesson).
- **Full unit suite:** 383+ checks run in CI on every push.
