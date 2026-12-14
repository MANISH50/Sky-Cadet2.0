# Project memory: SkyCadet 2.0

SkyCadet 2.0 is the premium-graphics version of SkyCadet, a beginner-friendly Android airliner flight sim.

**About this repository:**
- It started as a copy of SkyCadet v4.13, history kept, from `MANISH50/SecretVaultApp` (`Games/SkyCadet`).
- That original app stays as it is. **Never edit SecretVaultApp from work on SkyCadet 2.0.**
- The Godot project is at the repository root.

**It is a separate Android app:**
- package `com.skycadet.premium`, named "SkyCadet 2.0";
- its own one-time purchase, `full_pilot_2` (called Full Pilot in the game).

**Tech stack:**
- Godot 4.3, Mobile renderer, GDScript only.

Read these before starting work:
- `HANDOFF.md`: where every system lives, local commands and gotchas.
- `README.md`: what each feature does, by version.
- `QA_REPORT.md`: the last QA round (inherited from SkyCadet).

## Art rules (what changed from SkyCadet)
- **Code stays procedural and in GDScript.** Art may now be real files: textures, models and skies.
- **Where art comes from:**
  - CC0 sources (Poly Haven, ambientCG), each recorded in `assets/sources.json`;
  - or our own Blender scripts in `tools/blender/`;
  - never ripped or unclear-licence files.
- **Delivery: data-only packs on GitHub Releases**, downloaded by the app:
  - no scripts in packs, which CI checks;
  - Standard and HD versions;
  - the APK stays about 25 MB.
- **The code-drawn look always stays as the fallback**, so the game works with no pack and offline.
- **The premium look is visual only:**
  - never change the flight model, autopilot, lessons or missions for graphics reasons;
  - `World.ground_height()` must stay identical, because the wheels and physics use it.

## Working rules
- **Branches:** one per milestone, `feature/premium-pN`. When CI is green, fast-forward `main` to it. Open a PR only when asked.
- **Commit messages:** end every one with the attribution lines that the session supplies. Never put model names anywhere else.
- **Privacy:** keep the owner's personal details (email and so on) out of code, commits and external requests.
- **Definition of done:** a change is finished only when all four hold:
  1. the related unit tests pass;
  2. the play-through harness runs pass;
  3. README/HANDOFF are updated;
  4. it is committed and pushed, and the GitHub Actions run is green.

  Give the user the Actions run link. It carries the APK.
- **Ask first:** the user likes to approve big changes. Check in after every milestone. When asked to "test independently", use subagents to test and report first; fix only after the user says yes.

## Build and delivery (CI)
The workflow is `.github/workflows/skycadet2-android.yml`. It runs on every push. Its jobs:
- `test`: the full suite.
- `android`: debug APK, artifact **SkyCadet2-debug-apk**.
- `billing-plugin`: builds GodotGooglePlayBilling 2.0.0 from source.
- `play-release`: signed AAB, artifact **SkyCadet2-play-aab**.
  - It uses the secrets `SKYCADET2_KEYSTORE_BASE64`, `SKYCADET2_KEY_ALIAS` and `SKYCADET2_KEY_PASSWORD`.
  - Without them it signs with a throwaway key and names the file `*-TEST-SIGNED.aab`.

Gotchas:
- Artifacts can't be downloaded inside a cloud session. Send the user the run page link instead.
- Release files: packs go to the `skycadet2-packs-dev` release (later `skycadet2-packs`).

## Local setup (cloud container)
```
mkdir -p ~/godot && cd ~/godot
curl -sL -o g.zip https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_linux.x86_64.zip && unzip -oq g.zip
G=~/godot/Godot_v4.3-stable_linux.x86_64
$G --headless --import --path .
```
Commands:
- **Compile check:** `$G --headless --path . res://tests/check_scripts.tscn`. Its "failed: game_state.gd / store.gd" result is a known false positive.
- **Selected tests:** `ONLY=test_a,test_b $G --headless --path . res://tests/run_tests.tscn > log 2>&1`. Always write to a file, because a parse error makes the run hang silently.
- **New `class_name`:** run `--import` again first, or tests can't see it.
- **Log noise:** ignore `Parameter "m" is null` and `mesh_get_surface_count` spam.

## Play-through harnesses (`tests/qa/`)
The harnesses play like an obedient beginner and print one `RESULT OK|FAIL | …` line per run.
- **Lessons:** `PLAY=lesson:ID[:PLANE] $G --headless --path . -s res://tests/qa/boot_lesson.gd`
- **Missions:** `PLAY=mission:ID[:PLANE]|challenge:ID|daily:x`, with `-s res://tests/qa/boot_mission.gd`
- **Free flight and abuse:** `FREE=PLANE:START:AIRPORT:TIME:WEATHER:TRAFFIC`, with `-s res://tests/qa/boot_free.gd` and `ABUSE=stall|high|fueloff|gearup|bank|dive|random`. `ABUSE=gearup` is *expected* to end in a belly landing.
- **Options:** `KEEP_AP=1` keeps the autopilot on, so it autolands; `TRAFFIC=0..2`; `QA_DELAY`; `QA_DOIT_UI=1`.

**Regression set:**
- M1–M10;
- all 20 lessons, plus S4/S2/S6/E2 in `SC-T72`;
- `TRAFFIC=2` on M1/M7/M8;
- `ABUSE=high|fueloff|stall|bank`.

## Data and conventions
- **Missions:** M1_first_revenue … M10_low_cloud.
- **Lessons:** L1–L8, S1–S8, E1–E4. The harness needs the full ids from `data/lessons.json` (`L4_takeoff`, `S4_speed`, `E2_goaround` …); a short id now prints `RESULT FAIL`.
- **Planes:** SC-320 (free), SC-T72, SC-190, SC-350.
- **Free version:** L1–L4, M1, the SC-320, day and clear weather, plus the daily challenge. Everything else needs Full Pilot.
- **Data files:**
  - `data/coach.json`: save with `json.dumps(indent=1, ensure_ascii=False) + "\n"`;
  - `data/lessons.json`: save with `indent=2`.
- **Per-plane numbers** come from `data/aircraft.json`. Never hard-code SC-320 speeds.
- **`flight.gd`** is very large; grep for what you need.

## Roadmap: premium graphics
Each milestone ends with a check-in with the user.
1. **P1 Look test:**
   - pack pipeline forked from RotorCadet (`MANISH50/Helicopter-Stimulator`), Downloads screen, Lite/Medium/High/Ultra levels;
   - premium SC-320 exterior (done; the 3D cockpit moved to P2);
   - new sky;
   - photo-textured terrain around SKC.
2. **P2 Airports, cockpit and night:** the SC-320 3D cockpit with live screens; SKC, HBF and GUL in detail; night lighting, water and coast.
3. **P3 Fleet:** SC-T72, SC-190 and SC-350 models, cockpits and liveries; traffic uses LODs.
4. **P4 Weather and effects:** clouds, rain, storms, wet runway, touchdown smoke, heat shimmer.
5. **P5 Release:** Play AAB, packs promoted to stable, pre-launch report, QA round, performance tuning.
