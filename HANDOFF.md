# SkyCadet – handoff notes

This file is for picking the work up again. For what each feature does in the game, see `README.md`.

## What it is
SkyCadet is an Android airliner flight sim for beginners:
- Godot 4.3 and GDScript only.
- Everything is procedural: no imported models, textures or audio files.
- Plain-English coaching throughout.

**Delivery:**
- Push to branch `ccr-bf2da875-ax0l4b`.
- The GitHub Action `.github/workflows/skycadet2-android.yml` runs the full test suite, then builds the APK. The artifact is called `SkyCadet2-debug-apk`.

## Where things are
| Area | Files |
|---|---|
| Flight scene: glue for everything, missions, shutdown, callouts, cabin calls, crash | `scripts/flight.gd` (very large; grep for it) |
| Physics / systems / autopilot | `scripts/core/flight_model.gd`, `aircraft_systems.gd`, `autopilot.gd` |
| ATC, traffic, TCAS | `scripts/core/atc.gd`, `scripts/world/traffic.gd` |
| Coach (step help, hand gestures, highlights, DO IT FOR ME) | `scripts/core/coach.gd`, `data/coach.json`, `scripts/ui/hand_hint.gd` |
| Lessons / missions / challenges | `scripts/core/lesson_runner.gd`, `data/lessons.json`, `missions.json`, `challenges.json` |
| Height callouts, scoring, crash detection | `scripts/core/flight_monitor.gd` |
| Flight log, after-flight review, accident report | `scripts/core/flight_log.gd`, `scripts/ui/flight_review.gd`, `data/review.json`, `data/accidents.json` |
| Sound (engines, one-shots, radio, per-plane profile) | `scripts/core/audio_manager.gd` |
| 3D plane, flight deck, overhead, visor, wipers, props, gear, lights | `scripts/aircraft/aircraft_visual.gd` |
| Camera, head motion, look-around | `scripts/aircraft/camera_rig.gd` |
| 2D cockpit UI, panel layout, popups, checklists | `scripts/ui/cockpit_ui.gd` |
| Panel hardware look | `scripts/ui/panel_skin.gd`, `panel_bg.gd`, `lever.gd`, `touch_button.gd`, `yoke_pad.gd` |
| Rain drops and sun glare on the glass | `scripts/ui/windscreen_fx.gd` |
| Settings defaults / menu | `scripts/core/game_state.gd` (settings dict), `scripts/main_menu.gd` (`_option_row`) |
| Per-plane data | `data/aircraft.json` → `types.<id>`: `airframe`, `visual`, `ui_theme`, `flight_deck`, `sound` |

There are four planes:

| Plane | Controls | Thrust levers | Other |
|---|---|---|---|
| SC-320 (default) | sidestick | IDLE/CL/FLX/TOGA | calls "Retard" |
| SC-T72 turboprop | yoke | POWER: FI/CLB/MCT/TO | |
| SC-190 regional | yoke | | |
| SC-350 heavy | sidestick | | scale 1.6 |

## Premium art (SkyCadet 2.0)
- **Rule:** code stays procedural; art is CC0 or our own, shipped only in data packs (`dlc/<id>/`, never in the APK, no scripts inside). Every art user must fall back to the built-in look when the pack is missing.
- **Forked from RotorCadet** (each file says so in its first lines): `scripts/core/packs.gd` + `pack_job.gd` (download, resume, SHA-256), `scripts/ui/downloads.gd`, `scripts/render/graphics.gd` (Lite/Medium/High/Ultra, benchmark), `shaders/sky.gdshader`, `tools/*` (fetch_assets, make_textures, build_packs, make_manifest, publish_packs, pack_check, ci_sources, ci_shots, godot_uid), `tests/http_test_server.gd` and the pack tests.
- **Loading art:** `scripts/render/art.gd` (`Art.model()`, `Art.texture()`, `Art.resource()`; `SC2_NO_ART=1` or `Art.enabled = false` turns it off). `Quality.full()` is 0..3; `Quality.level()` stays 0..2 for old callers.
- **SC-320:** `data/aircraft.json` `visual.model` names the glTF. `AircraftVisual._use_premium_model()` hides the built-in meshes and moves the model's pivots (`Flap_i`, `Aileron_i`, `Spoiler_i`, `Elevator_i`, `Rudder`, `Fan_i`, `Reverser_i`, `Gear_i`, `Axle_i`, `Wing_i`) onto the existing hinge nodes, so `update_from()` is unchanged. Object names in `airliner.py` are the contract; `test_premium_visual` checks it.
- **Ground:** `shaders/ground.gdshader` `photo_ground()` (on when `use_art`); the layer order in `tools/make_textures.py` must match its comment. The field grid only bends with the pack, so the fallback is pixel-identical.
- **Sky:** `World._premium_sky()` (Medium and up with or without the pack: it needs no art).
- **Commands:**
  - build the art and pack: `GODOT=$G tools/build_art.sh sd|hd` then `tools/pack_check.sh export/packs/core-sd-v*.pck` (needs Blender 4 + python3-numpy, Pillow, and `assets/cache` from `tools/ci_sources.sh` or `tools/fetch_assets.py`);
  - look screenshots: `VK_ICD_FILENAMES=<lavapipe icd> SHOTS=premium PREMIUM_ONLY=final_orbit QUALITY=2 xvfb-run -a $G --path . --rendering-method mobile res://tests/screenshots.tscn -- /tmp/shots`.
- **CI test job:** the suite runs under a 40-minute `timeout` and the job passes only on the line `== N passed, 0 failed ==`, because Godot once hung on exit after every test had passed.
- **CI:** `sources` → `art` (Standard and HD packs, pack check, render check on the `skycadet2-ci-shots` release) → `publish-packs` (`skycadet2-packs-dev`, read by debug builds). Generated files (`dlc/*/*` except `pack.json`, `assets/cache`, `build/`) are git-ignored.

## How to run things locally
```
G=<path to Godot_v4.3-stable_linux.x86_64>
cd /path/to/sky-cadet2.0
$G --headless --import --path .                                   # needed after adding a new class_name
$G --headless --path . res://tests/check_scripts.tscn              # compile check
ONLY=test_a,test_b $G --headless --path . res://tests/run_tests.tscn > log 2>&1   # selected tests
$G --headless --path . res://tests/run_tests.tscn > full.log 2>&1   # full suite, ~25-30 min
SHOTS=v49 VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
  $G --path . res://tests/screenshots.tscn -- <outdir>              # screenshots (groups: v47, v48, v49...)
```
Notes for running:
- `check_scripts` always reports "1 failed: game_state.gd". This is a known false positive.
- Always write test output to a file. A parse error makes the runner hang silently, and piping into `tail` hides it.
- `Parameter "m" is null` spam in headless logs is harmless and was there before this work.
- Extra test switches:
  - `SKY_DEBUG=1` turns on debug prints (traffic, ATC, collisions).
  - `ONLY_LESSON=<id>` limits the flying-school test to one lesson.

**Last state:** commit 87289e3; full suite 375/375 passed; CI build green.

## Rules the tests depend on (don't break these)
- Throttle detent values must stay 0 / 0.82 / 0.92 / 1.0, whatever the labels say.
- Keep every control id: `btn.*`, `ovh.*`, `controls[...]`.
- `Bg` stays a ColorRect.
- Gear and park-brake stay TouchButtons.
- The coach's "BAT" text stays.
- Engine sound test (`test_v46_engine_sound`):
  - Simple stays mono.
  - Louder must be more than 1.15x the RMS of Simple.
  - Peak stays at or below 0.85.
  - `set_mix` keeps its 8 arguments.
  - All new sound goes through `set_env` and `oneshot`, which default to silent.
- Keep the `prop_hz` test.
- `aircraft.json`: edit it as text. Don't `json.dump` it, because that reformats the whole file.
- In GDScript, give an explicit type (`var x: bool = ...`) when `:=` can't infer it. This happens when a value comes from a Dictionary or Variant.

## Owner preferences
- Realism should feel like a real pilot's cockpit, not a game.
- Keep for beginners: the touch controls, plain English, the coach, hand gestures and highlights.
- Deliver as a push, then the CI APK link, then screenshots, then a short summary.
- Commit trailer:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` and `Claude-Session: …`
- No model names in code or commits.
- No PR unless asked.

## Version history (one line each)
- **v2–v4.3:** coach, rewind/replay, assists, challenges, graphics quality, clouds/rain, Follow-the-green guidance.
- **v4.4:** Flying School S1–S8, easy stick, 3 new planes, hangar.
- **v4.5:** lessons E1–E4, flight log and review, island airport, mixed traffic.
- **v4.6:** park and shut down (ATC SHUTDOWN/SECURED, lesson L8, Skip shutdown −5); engine sound Simple/Louder.
- **v4.7:** traffic None/Less/High with queues, TCAS, ATC go-around, runway incursion, crash sequence and accident report.
- **v4.8:** per-plane 3D flight deck built by angles (`flight_deck` block); hardware-look panel; head motion; flight-deck sounds; radio click and squelch; FO and cabin calls; real ATC phrases; 6-blade props; strobes.
- **v4.12:** QA round fixes (see QA_REPORT.md).
- **v4.13:** autoland (LAND → FLARE → ROLL OUT in `autopilot.gd`; per-plane `flare_ft` in `aircraft.json`); height-based glide path near the runway; DO IT FOR ME flare height scales with the sink rate; autoland hint replaces "AP off" outside lessons; T72 L6 flap speeds.
- **v4.9:** 3D overhead lights; glance return; rain drops and wipers; sun glare and visor; crew checklists (READ WITH FO); worded radio-altimeter callouts; per-plane `sound`; wheel spin and struts; wing flex; contrails above FL260; brighter night landing lights; Panel lights and Left-handed settings.

## Autopilot and autoland (v4.13)
- **Vertical modes:** ALT, VS, GS, then **FLARE** and **ROLLOUT** (autoland). `ap.autolanding()` is true in GS, FLARE and ROLLOUT.
- **Ground:** on the ground the autopilot only stays on for the rollout after an autoland. It then hands over below 6 kt and sets `autoland_done`; the flight scene shows the toast.
- **`ap.update()` outputs:** it can now return `rudder` and `brake` as well as elevator, aileron and throttle. `_sim_step` applies them; the pilot's own rudder or toe brake wins.
- **Thrust:** `_auto_retard()` (the "Retard" callout) skips autolands, because the flare manages the thrust itself.
- **Testing:** `KEEP_AP=1` on any QA harness gives a pilot who never taps AP off.

## How the cockpit view works
- Screen is 1920×1080.
- Vertical field of view is 68°, so the focal length is f ≈ 800 px.
- The top bar is about 80 px and the panel 400 px, so you can see 3D between y = 80 and y = 680.
- Flight-deck parts are placed by azimuth and elevation around the eye: `_at(az, el, d)`, `_band`, `_strut`.
- The FCU, compass and overhead labels are `Label3D`s that face the eye (`looking_at(+dir)`), so the text isn't mirrored.
- `default_pitch()` puts the horizon at 55% of the visible band.

## Tried and dropped
- **Visible landing-light beam cones:** they filled the windscreen with solid wedges from both inside and outside. Replaced by brighter spot lights.
- **Skipped on purpose:**
  - The head tilting with the plane in turns, because of motion sickness.
  - A "seat-in" intro, because it slows the start of a flight.
  - An RA countdown on screen, because the spoken callouts are enough.

## Open items / next ideas
- Contrails haven't been looked at on screen yet; it needs a flight above FL260.
- None of the sounds have been heard on a real phone; check the levels there.
- The `eicas` flag in `ui_theme` still turns on the extended engine page on the SC-350. `flight_deck.alert_page` (ECAM/EICAS/TP) is not used yet.
- Possible next steps:
  - turboprop round gauges (TQ/NP/ITT);
  - a single strip for mission/trip/glide;
  - haptics Off/Subtle/Full;
  - rain sound on the glass;
  - shadows in the cockpit at high quality.
