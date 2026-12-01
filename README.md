# SkyCadet Flight Academy

A cockpit-first airliner flight simulator for Android, built with **Godot 4.3** (GDScript).
You learn and fly the **real-world procedures** of a twin-jet airliner (the fictional SC-320):
cockpit flows, checklists, ATC clearances, engine start, taxi, V-speeds, rotation, flap and gear
schedules, autopilot, ILS approaches and landings.

Everything (aircraft, airports, terrain, instruments, sounds) is procedurally generated, so there
are no third-party assets.

## What's in the game

### Flight School (guided training)
An on-screen flight instructor explains every step, highlights the exact switch or lever to touch
with a pulsing arrow, waits for you to do it correctly, and speaks the callouts.

| # | Lesson | What you learn |
|---|--------|----------------|
| 1 | Cockpit Familiarisation | PFD, ND, engine display, yoke, rudder/tiller, thrust levers, flaps, gear, brakes, panels, cameras |
| 2 | Cold & Dark: Power-Up and Engine Start | Battery, nav lights, APU start, APU bleed, fuel pumps, ATC start clearance, beacon, engine start (N2 > 20% before fuel, light-off, EGT), after-start flow |
| 3 | Taxi | Taxi clearance, taxi light, flaps, parking brake, idle-thrust taxi, tiller steering, holding point, before-takeoff checks |
| 4 | Takeoff | Takeoff clearance, line-up, TOGA, 100 kt / V1 / Rotate callouts, rotation to 15°, positive rate - gear up, thrust reduction, flap retraction |
| 5 | Climb, Cruise & Autopilot | FCU speed/heading/altitude, A/THR, AP, level-off, seat-belt sign, hand-flying level for 30 s |
| 6 | ILS Approach | Deceleration, flap/gear schedule, APPR arming, localizer & glideslope capture, landing checklist, stabilised approach |
| 7 | Landing | Hand-flown final, PAPI, flare at 30 ft, touchdown, reverse thrust, braking |

### Passenger Flights (career)
Six full flights between **Cadet International (SKC)** and **Harbor Field (HBF)**, 50 nm apart:
calm morning, crosswind, sunset with gusts, night in low visibility, an **engine failure after
takeoff**, and a captain's check ride. No instructor here: an examiner scores you instead.

* Passengers and fuel change the aircraft weight and V-speeds.
* Passenger comfort reacts to G-forces, bank angle, steep descents and hard landings; a PA
  announcement and smooth flying keep them happy.
* Penalties for real mistakes: taxiing or taking off without clearance, taxi over 30 kt, flap/gear
  overspeed, stall, GPWS warnings, seat-belt sign off near the ground, transponder in standby, tail
  strike, hard landing, long/short landing, leaving the runway...
* Score, stars, XP and pilot ranks (Cadet → Training Captain), plus a pilot logbook.

### Free Flight
Start cold & dark at the gate, ready to taxi, lined up on the runway, on an ILS approach or on short
final.

## Follow the green marks (v4.3)

- **The hand shows each new move once**, then it stops. It comes back only for the next new move. If you are still stuck after a while, DO IT FOR ME appears.
- **A live green ring on the stick pad** shows where to hold the handle right now to follow the path. Keep the handle in the ring: it says FOLLOW, GOOD! when you are in it, and LET GO when it is back in the middle.
- **Green marks on the levers**: THRUST, FLAPS and STEER show a green box at the spot to slide to. It turns solid when the handle is there.
- The hand now appears after 2 seconds by default. You can change this in Settings.

## Steady flying and a simple instructor after takeoff (v4.2)

- **Steady stick** (Beginner and Normal; Pro flies the raw aircraft). Let go of the stick and the plane keeps flying the way it was going, like a modern fly-by-wire airliner. Level flight stays level, a gentle climb stays a gentle climb, and it levels off by itself at the height set on the FCU (ALT). Small wing tilts level out by themselves. The stick is also gentler at high speed. You can switch it off in Settings.
- **Simple height and direction hints.** When you fly by hand, the coach says "A bit too low - we want 8000 feet. Drag the stick DOWN a tiny bit, then let go", or "Turn RIGHT to follow the pink line". The hand shows the small move and a green ring marks where to hold the stick. Once you are correcting, it tells you to let go.
- **Where am I in the trip?** A line above the status bar shows "CRUISE · 82 km to Harbor Field · start going down in 36 km". The map shows the destination with a green arrow and "LAND HERE" on the runway.
- **Clear landing start.** About 10 km before it is time to descend, the coach says "Soon we go down to land" with a timer. Then it tells you to set ALT to 3000 and how to go down gently, and the green rings lead to the runway.
- Lesson 5's "keep the height" step is now 15 seconds, with the same live hints.

## Easier guide and shorter start (v4.1)

- **One action per step.** Every step now asks for one thing only, for example "Tap APU BLEED to turn it off", then "Now tap MASTER". When you do it, a green **✓ Done!** shows and the next step appears straight away.
- **Read earlier steps again.** Tap **< BACK** in the guide box to see what you were told before. Tap **NOW >** to return; it also goes back by itself after 10 seconds.
- **A timer on every wait.** The APU start, engine start, pushback, climbs and holding for traffic all show "Wait 0:12" with a bar.
- **No guessing at the red lights.** If a plane is landing when you say "ready for departure", the tower says roughly how many seconds you will wait. It then clears you by itself as soon as the runway is free, and the red stop lights at your holding point turn off. Planes far out on approach go around so you go first, so the wait is never more than about a minute.
- **A hand gesture on every step**, including recovery: if the plane banks, dives or climbs too steeply, the hand appears at once and a green "HOLD HERE" ring shows where to hold the stick.
- **Shorter journey.** Faster APU start, engine start, pushback and taxi, so a beginner is in the air in about 3–4 minutes from a cold and dark cockpit.

## Clear view outside (v4)
* **Haze only in the distance:** depth fog starts a few km away, so nearby ground is crisp.
* **Surfaces you can tell apart:** darkest asphalt = runway (white markings, rubber marks),
  lighter grey = taxiways (wide yellow centre line, double yellow edge lines, green centre-line
  lights), pale concrete slabs = apron (stand numbers, red STOP bars), mowed-stripe grass.
  Painted "A1 / A3 / A5" at the holding points, taxiway location/direction signs.
* **Roads and cars:** a dual carriageway from the terminal to the city, terminal kerb road,
  a car park full of cars, a perimeter road outside the airport fence, and a street grid in each
  city. Roads use WHITE markings (taxiways use YELLOW). Cars, taxis and buses drive in their lanes;
  headlights, tail-lights and street lights at night.
* **Countryside:** farm fields with hedges and forest patches, so height and speed are easy to
  judge; approach paths are always over land. City buildings have windows and roofs.
* **Traffic you can recognise:** other airliners wear their own airline colours (Coastal,
  Sunline, Northair, Islander, Blue Gull) with matching callsigns; apron vehicles are tugs,
  catering trucks, baggage trains, fuel trucks, buses and a fire engine. Optional labels show
  name, what they are doing and distance; other aircraft also appear as diamonds on the map.
* Thinner, dark window frame in the cockpit.
* Technical: flat ground layers use a distance-scaled depth offset (`shaders/layered.gdshader`)
  so runway, markings and roads never flicker far away. On Low quality the countryside texture,
  street lights, fence panels and roofs are skipped to stay fast.

## Coach - step-by-step help (v3)
The game is hard for a first-timer, so a **Coach** now guides you in every mode (passenger
flights, free flight, challenges; in lessons it adds safety warnings on top of the instructor):
* One short, plain-English instruction at a time ("Turn on the power: tap BAT.", "Too fast!
  Slide THRUST all the way DOWN to IDLE."), with the control highlighted. The rules are in
  `data/coach.json` (86 rules: recovery first, then the real procedure, then flying hints).
* **Recovery warnings** win immediately: taxiing too fast, stall, tilting more than 40 degrees,
  nose too high, diving, sinking near the ground, overspeed, wheels up on final. The stick pad
  glows red and the phone vibrates.
* **Hand gestures**: if you hesitate (5 / 8 / 12 s, Settings) an animated hand shows exactly what
  to do on the real control for about 3.5 s: tap a button, hold BRAKES, drag the stick, slide the
  THRUST / FLAPS / SPEED BRAKE levers, or steer left/right. Inside a closed panel it first taps
  OVHD / PED / FCU.
* **DO IT FOR ME** appears after two demonstrations: the game presses the button for you or
  briefly flies/drives the move (slows down and brakes, lines up on the runway, rotates, follows
  the guidance, flares, taxis along the green arrows).
* Panels close automatically while taxiing so they don't hide the windscreen.
* The stick pad says NOSE UP / NOSE DOWN / TURN LEFT / TURN RIGHT and shows what your current
  input does; the slider is labelled STEER on the ground.
* All lesson texts were rewritten in short, everyday English; the detailed reasons moved to WHY?.
* Settings: "Coach: tell me every step" and "Show me with a hand" (both on by default).
* Tested by an "obedient beginner" who only presses DO IT FOR ME: it completes the whole
  SKC -> HBF passenger flight from cold & dark to parked at the gate.

## Learn faster (v2)
* **Flight director + sky path:** green FD bars on the PFD and 3D hoops in the sky show exactly
  where to fly on takeoff, along the route and down the ILS (green = on path, amber = off), plus a
  glide-path ribbon to the runway. A test shows that simply following the bars flies the ILS to
  within a few metres.
* **Rewind & replay:** REW goes back 10 seconds (free in lessons, -2 points in passenger flights;
  also offered after a crash). After landing, *Watch Replay* plays the last approach with chase,
  tower and wheel cameras, slow motion at touchdown and live data.
* **Assist levels:** Beginner (auto-rudder incl. engine-failure yaw and runway centreline hold,
  stall and bank protection, FLARE cue, gentler grading), Normal, Pro (no aids, stricter, +25% XP).
* **Challenges:** 7 two-minute scenarios (butter landing, 25 kt crosswind, engine failure at V1,
  go-around, night approach in mist, short-field stop, taxi time trial) plus a **daily challenge**
  with date-seeded weather and double XP.
* **Badges** (13) shown in the logbook, **vibration** on touchdown/stall/warnings, a **WHY?**
  button on instructor steps explaining the real-world reason, and **instructor tips** in every
  debrief based on what went wrong.

## Graphics & atmosphere (v2)
* **Graphics quality** Low / Medium / High (render scale, shadows, MSAA, glow, tree/building
  counts, cloud and particle counts, water shader). Low renders about 3.5x faster than High.
* **Weather:** cumulus cloud layers you fly through (whiteout and bumps inside), rain with drops
  streaming over the windscreen, thunderstorms with lightning and thunder, animated sea with
  sun glint, sun glare and lens flare.
* **Effects:** tyre smoke on touchdown, engine exhaust shimmer, contrails above FL260, wingtip
  vapour at high angle of attack in humid air, runway spray, reverser dust.
* **Living airports:** AI airliners that land and take off, sequenced around you (they go
  around or hold short; ATC tells you to hold for landing traffic), apron vehicles with flashing
  beacons, a pushback tug and jet bridge for nose-in stands, a rotating airport beacon at night.
* **3D cockpit:** live FCU readout on the glareshield, glowing display edges, side consoles,
  first officer's seat and a warm flood light at night.

## Realism features
* Force-based flight model: lift from angle of attack with flap/gear/spoiler effects, ground
  effect, stall and stall warning, drag rise, thrust lapse with altitude and speed, turbofan
  spool-up lag, fuel burn and weight, wind, gusts and turbulence.
* Body-frame rotation: banking produces a real coordinated turn, the nose weathervanes into the
  wind, and an engine failure yaws the aircraft (use rudder).
* Ground handling: nosewheel steering, rolling friction, wheel brakes, parking brake, autobrake,
  ground spoilers and reverse thrust. Tail strikes are detected above 11.5° nose up.
* Systems: battery, APU, bleed air, fuel pumps, engine start sequence with hot-start detection,
  exterior lights (beacon, strobes, nav, landing, taxi), transponder, gear hydraulics and
  weight-on-wheels gear lock.
* Instruments drawn live: PFD (attitude, flight path vector, speed tape with V-speeds and limits,
  altitude, vertical speed, ILS deviation, radio altitude, flight mode annunciator), ND (route,
  runways, wind, ranges), engine and warning display with checklists and messages.
* Warnings: master warning/caution, STALL, OVERSPEED, CONFIG, GEAR NOT DOWN, SINK RATE, TERRAIN,
  BANK ANGLE, ENG FAIL; radio-altitude callouts (2500, 1000, 500, minimums, 50...10).
* Autopilot: HDG, NAV (route), ALT/V-S, LOC/G-S approach, autothrust; instinctive disconnect
  when you move the yoke.
* Scripted ATC (delivery, ground, tower, departure, approach) with text-to-speech.
* Airports with runway markings, edge/centre-line/approach lights, PAPI, taxiways, stop bars,
  holding-point signs, terminal, tower, hangars, windsock. Time of day and visibility.

## Controls (touch, multi-touch)
* **Yoke pad** (bottom left): drag down = pull back (nose up), up = push, left/right = roll.
  Springs back to centre. Invert in Settings if you prefer.
* **Rudder / tiller** slider: nose-wheel steering on the ground, rudder in the air.
* **Thrust lever** with IDLE / CL / FLX / TOGA detents, **REV** for reverse thrust.
* **Flaps** 0-1-5-15-30, **speed brake**, **GEAR**, **BRAKES** (hold), **PARK BRK**, pitch **TRIM**.
* Top bar: pause, **CAM** (Cockpit, Wide, 360° orbit, Top), **OVHD** overhead panel,
  **PED** pedestal, **FCU** autopilot, **CHKL** checklists, **ATC** radio, hide panel,
  **SIM** rate (x1/x2/x4/x8 above 1500 ft), master caution/warning.
* Cockpit view: drag the windscreen to look around, double-tap to reset. 360° view: drag to
  orbit, pinch to zoom.

## Project layout
```
project.godot, export_presets.cfg   Godot project + Android export preset
scenes/                             main_menu.tscn, flight.tscn
scripts/core/                       flight_model, aircraft_systems, autopilot, atc,
                                    flight_monitor (examiner), lesson_runner, audio, game_state
scripts/world/                      world (terrain, sky, scenery), airport (runways, lights, PAPI)
scripts/aircraft/                   aircraft_visual (model, lights, surfaces), camera_rig
scripts/ui/                         cockpit_ui, pfd, nd, ewd, yoke_pad, lever, touch_button
scripts/flight.gd                   flight scene: ties everything together
data/lessons.json, missions.json    lesson steps (with conditions) and missions
tests/                              headless test suite + screenshot renderer
```

Lessons are data: each step has instructor text, the control to highlight and a condition
(a Godot `Expression` over `s` = systems, `f` = flight model, `w` = flight scene, `ap` = autopilot).

## Running
1. Install [Godot 4.3](https://godotengine.org/download) (standard build).
2. Open `Games/SkyCadet/project.godot` and press Play. On desktop the mouse acts as one finger.

## Building the Android APK
**From the Godot editor:** Editor → Manage Export Templates → download 4.3 templates. Then set
up the Android SDK, a JDK 17 and a debug keystore in Editor Settings → Export → Android
([guide](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_for_android.html)).
Then Project → Export → **Android** → Export Project (`export/SkyCadet.apk`).

**From GitHub Actions:** the workflow `.github/workflows/skycadet-android.yml` runs the tests
and builds a debug APK, which you can download from the run's artifacts.

## Tests
```
godot --headless --path . res://tests/run_tests.tscn
```
The suite (98 checks) also covers the flight director, rewind, pushback, AI traffic runway
safety, assists, badges and every challenge, and runs the full flight at Low and High quality.
It checks the atmosphere, V-speeds, takeoff distance, stall, idle glide, turning, taxi
handling, the engine start sequence, all lesson/checklist conditions and ILS geometry, then flies
two integration runs: a full SKC → HBF flight (takeoff, NAV route, descent, ILS capture, flare,
landing, rollout) and lesson 2 driven only by its own instructor steps.

`tests/screenshots.tscn` renders screenshots of the menus and the different views (needs a display).
