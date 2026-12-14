# SkyCadet 2.0

The premium-graphics edition of SkyCadet, a beginner-friendly Android airliner flight sim. It is a separate app (package `com.skycadet.premium`) that started from SkyCadet v4.13; the original SkyCadet stays unchanged in `MANISH50/SecretVaultApp`. The flying, lessons and missions are the same; the graphics are being rebuilt with real art (see the roadmap in `CLAUDE.md`). The version sections below are inherited from SkyCadet.

A cockpit-first airliner flight simulator for Android, built with **Godot 4.3** (GDScript).
You learn and fly the **real-world procedures** of a twin-jet airliner (the fictional SC-320):
cockpit flows, checklists, ATC clearances, engine start, taxi, V-speeds, rotation, flap and gear
schedules, autopilot, ILS approaches and landings.

The code draws everything it needs, so the game always works offline. The premium art (CC0 textures and our own Blender models) comes as optional downloadable packs; see the next section.

## Premium graphics, part 1: the look test (2.0 P1)
The first step of the premium redesign. The flying, lessons, missions and scores are unchanged; only the look is new, and only when the art is on the phone.

- **Art comes as a download, not in the APK.** The APK stays about 25 MB. On first launch (or from **Downloads** in the menu) the game fetches the **Core art** pack: Standard (smaller) or HD. Downloads resume after a dropped connection, are checked with SHA-256, and can be removed again. Without the pack, or offline, the game draws its classic built-in look.
- **The SC-320, rebuilt.** A detailed model made by our own Blender script (`tools/blender/airliner.py`): smooth fuselage with a belly fairing, cabin windows and doors, swept wings with winglets and flap-track fairings, engines with spinning fan blades, a tilted fin with the airline title, and gear with tyres. Its flaps, ailerons, spoilers, elevators, rudder, reversers and gear move exactly as before. Paint has baked ambient occlusion and a clear coat on High and Ultra.
- **A new sky.** Real sun position for the time of day, layered cumulus and cirrus, a soft horizon haze, sunset colours and stars at night.
- **Photo-scanned ground.** Grass, crops, soil, forest floor, rock, cliff, gravel and sand textures (CC0 from Poly Haven and ambientCG) laid over the same terrain. The farmland no longer forms one big chessboard: the fields turn and stretch from area to area. The terrain heights the wheels use are identical.
- **Four graphics levels:** Lite, Medium, High and Ultra. The game picks one from a short check of your phone; change it in **Settings**, together with 30 or 60 fps.

Not in this step yet: the 3D cockpit (the cockpit view still uses today's instrument panel), detailed airports, night city lights, the other three planes and the new weather effects. They follow in P2 to P4 (see `CLAUDE.md`).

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

## Landing guide and play-test fixes (v4.10)

- **Landing guide card** in passenger and free flights (not in the lessons, where the
  instructor already guides you). On every approach a card on the left of the windscreen shows:
  - the distance to the runway;
  - your height against the glide path ("on the path", "300 ft HIGH - go down more");
  - your speed against the speed to aim for;
  - the landing steps in order: slow down, flaps, gear, spoilers, landing speed, glide path,
    flare, reverse and brakes.
  - Each step is ticked off when done, and the next one is highlighted.
  - The speeds are this plane's own limits.
  - Tap the card to fold it to one line. Turn it off in Settings.
- **Approach speeds per plane:** the coach's slow-down, flap, gear and flaps-in speeds come from
  each plane's own limits, so the turboprop no longer overspeeds its flaps.
- **Speed protection:** the automatic thrust never aims for a speed above the current flap, gear
  or maximum-speed limit.
- **Traffic on final:** AI arrivals are not added beside you on a long final. One behind you
  slows down to stay 5 km back instead of overtaking.
- **Engine failure on takeoff (E3):** DO IT FOR ME keeps the plane on the centre line through the
  takeoff run.
- **Play-test fixes from flying every lesson, mission and challenge:**
  - engine-failure coaching;
  - crosswind runway keeping;
  - the go-around TOGA call;
  - the island line-up;
  - the taxi lesson stop;
  - the crash debrief;
  - the flare timing;
  - the instructor box size.

## More of the real flight deck (v4.9)

- **Overhead panel:** look up (drag the view) to see the overhead lights. BAT, APU, PUMPS, ENG1, ENG2, XPDR, BCN, NAV, STROBE, TAXI, LAND and BELTS light up as you set the switches.
- **Look around like a pilot:** drag the windscreen to glance at the wing or the runway. A moment after you let go, the view drifts back to straight ahead. Setting: **Look-around** has two choices, Return and Stay.
- **Rain on the windscreen:** drops gather on the glass and run up it in the airflow, and the wipers sweep them away.
- **Low sun and the sun visor:**
  - A low sun ahead washes out the glass.
  - **OVHD > SUN VISOR** pulls the tinted visor down and softens the glare.
- **Crew checklists:** in CHKL, **READ WITH FO** makes the first officer read each item ("Flaps?"). You answer **CHECKED**. The FO only moves on when the item is really done, and says when the checklist is complete.
- **Height callouts in words:** "Twenty five hundred, One thousand, Five hundred, ... Minimums, One hundred, Fifty, Forty, Thirty, Twenty, Ten".
- **Each plane sounds different** (`data/aircraft.json` → `sound`):
  - SC-190: a quieter, higher note (the engines are at the back).
  - SC-350: a deep big-fan roar.
  - SC-T72: the slow "wow-wow" beat of two propellers.
- **Outside:**
  - The wheels roll, and the struts squash at touchdown and settle.
  - The wings flex under g, about 2.5 times more on the long-span SC-350.
  - Contrails form behind the jets above FL260.
  - The landing lights shine brighter at night.
- **Settings:**
  - **Panel lights** (Night / Dim / Full) for a dark room.
  - **Hand: Left-handed** puts the stick on the right and the thrust levers on the left.

Tests: `test_v49_realism`.

## A real flight deck in every plane (v4.8)

Four research passes looked at the 3D cockpit and camera, the 2D panel, how the planes differ, and the sound, radio and crew. The goal: it should feel like you are sitting in the left seat, not playing a game.

- **You sit in a real cockpit.** Each plane has a 3D flight deck around your eye: the glareshield with the autopilot panel (FCU) above the screens, window frames and posts, rounded corners on the regional planes, a standby compass that turns with the heading, sun visors, and wipers that sweep in the rain. Below the glareshield you see your own sidestick (SC-320, SC-350) or yoke (SC-T72, SC-190). The default view puts the horizon in the middle of the windscreen.
- **Each plane has its own deck** (`data/aircraft.json` → `flight_deck`):
  - SC-320: blue-grey panel, THRUST quadrant IDLE / CL / FLX / TOGA, "Retard" call.
  - SC-T72: warm brown cockpit with thick frames, POWER levers FI / CLB / MCT / TO, single strobe.
  - SC-190: navy cockpit with big windows, IDLE / CLB / MCT / TO.
  - SC-350: charcoal deck with the black painted window mask and a double strobe.
- **The panel is hardware.** Painted metal plates with screws, dark glass bezels around the screens, and engraved labels. The thrust levers sit in a slotted quadrant with gates, the flap handle is a wing-shaped knob, the speedbrake is a paddle, and the buttons are real caps with lit legends. At night the panel dims and the labels glow warm.
- **Your head moves like a pilot's.** You are pushed back on the takeoff run, dip at touchdown and feel runway bumps. The setting **Head movement** has three choices: Off, Normal and Strong.
- **Calmer overlays.** Mission, trip and callout text sits in small smoked-glass boxes instead of floating outlined text. Traffic labels are smaller. In outside views the controls dim and the status line shows IAS / ALT / V/S / HDG.
- **Flight deck sounds**:
  - switch clicks and lever detent clunks;
  - the gear lever, the gear motor and the lock thunk;
  - airflow roar from the gear, flaps and spoilers;
  - the flap motor;
  - the touchdown thump and tyre chirp, then the nose wheel;
  - runway joints;
  - the avionics fan when the battery is on.

  All of these stay inside the speaker-safe limiter.
- **Radio and crew:**
  - The radio has a key click and static before ATC speaks, and a squelch tail after.
  - ATC uses real phrases: "report ready for taxi", "hold position".
  - The first officer calls 100 knots, V1, Rotate and Positive rate; these show as `FO:` subtitles.
  - The cabin crew calls "boarding complete", "cabin secure" and "doors disarmed", each with the cabin chime.
- **Outside:** the turboprop has six-blade propellers that blur into a disc at power, and it no longer shows jet reverser sleeves.

Tests: `test_v48_flight_deck`.

## Traffic, queues, TCAS and accidents (v4.7)

Other planes now share the airport with you, and mistakes have real consequences.

- **Traffic setting** (Settings → Traffic, used by passenger flights and free flight):
  - **None**: an empty sky.
  - **Less**: a few planes come and go, as before.
  - **High**: a busy airport.
    - Up to 9 planes (fewer on low graphics quality).
    - A row of planes waits at the holding point, and you join the end of the line.
    - Arrivals land one after another between the departures.
- **Your turn**: ATC tells you your place in the line, for example "Number 3 for departure: 1 landing and 1 departing ahead of you". The coach says "Wait your turn" until the runway is yours.
- **Plane ahead**:
  - On the ground, the coach warns when another plane is close in front and tells you to brake.
  - Auto-taxi slows down and stops behind the plane in front.
  - The AI planes also stop behind each other and behind you.
- **TCAS** in the air:
  - "TRAFFIC, TRAFFIC" when another plane is close.
  - "CLIMB, CLIMB" or "DESCEND, DESCEND" when a collision is near, with a hand showing the move and DO IT FOR ME.
  - "Clear of conflict" when the danger has passed.
- **ATC go-around**: if the runway is still busy when you are on short final, the tower orders "Go around". The coach shows TOGA.
- **Penalties**: entering the runway without a clearance (runway incursion) and landing on an occupied runway.
- **Accidents**: hitting another plane on the ground, a mid-air collision, flying into terrain, leaving the paved surface, a very hard landing, a gear-up landing, a wingtip strike and landing in the water. Each accident plays out like this:
  1. A red flash and a CRASH banner, impact sound, vibration and a camera shake.
  2. A few seconds of slow motion with the camera circling the wreck. The effects depend on the accident: a fireball and black smoke, sparks and grey smoke for a belly slide, or spray and steam on water. In a collision, the other plane stops too.
  3. An **Accident Report** with:
     - the case number and type of accident;
     - the plane at impact: speed, down rate, bank, pitch, gear and flaps, thrust;
     - **what happened**, a timeline of the last minute;
     - **why it happened**;
     - **how to avoid it**.
  4. Buttons: **Watch the crash** (replay of the last 20 s), **Rewind 10 s & retry**, **Practise** (the lesson that trains that skill), Fly Again and Main Menu.
- Lessons keep the light traffic, so learning stays calm.

## Park, shut down and secure the plane (v4.6)

A flight now ends the way it does for real pilots: parked at the gate with everything switched off.

- **After landing** the coach does the clean-up: flaps up, spoilers disarmed, strobe and landing lights off, taxi light on, then ask ATC for the gate and follow the green line.
- **At the gate**, set the PARK BRK and the ground crew says "Chocks are in, you can shut down". The coach then walks you through, one switch at a time, each with a hand showing the tap and DO IT FOR ME:
  1. APU on for power;
  2. ENG 1 and ENG 2 FUEL to CUTOFF;
  3. wait for N1 to reach 0, then BEACON off;
  4. SEAT BELTS off (the jet bridge drives to the door and the passengers leave);
  5. fuel pumps, lights and transponder off;
  6. APU off and the BATTERY last.

  The screens go dark: **cold & dark**.
- **Phase card**: after landing it shows SLOW DOWN → TAXI IN → PARK → SHUT DOWN → SECURED, with the next switch to press.
- **Missions and free flight** finish when the plane is secured.
  - Securing the plane gives +5 points.
  - **SKIP SHUTDOWN** is always there if you just want to stop; it costs 5 points.
  - The debrief lists anything still switched on.
- **Friendly warnings** for mistakes:
  - an engine switched off while still rolling or before the parking brake is set;
  - the beacon switched off while the engines still turn;
  - the battery switched off before the APU.

  The after-flight review gets a **SHUT DOWN** score and a tip.
- **New lesson 16, "Taxi In, Park & Shut Down"**: it starts just after touchdown and ends cold & dark, in the plane you chose. The landing lessons (15, Circuit, Go Around, Crosswind) offer it at the end.
- **Checklists**: new AFTER LANDING list; the PARKING list becomes PARKING & SHUTDOWN. Both tick themselves.
- **Clearer flaps words**: "Flaps out" = lever up, the flaps slide out to fly slowly; "Flaps in" = lever to 0, the flaps go back into the wing.
- **Engine sound setting** (Settings, and in the pause menu):
  - **Simple** is the original sound.
  - **Louder** has a higher, louder and wider (stereo) jet whine, plus a fan buzz at high thrust. Its pitch drags down slowly when you bring the thrust back.
  - Speaker safety in Louder:
    - a soft limiter caps the peak at 0.85 of full scale;
    - deep bass is filtered out;
    - the volume is never boosted above 0 dB.

## Landing practice, emergencies, flight review and an island (v4.5)

**The new planes, finished**
- Airliners landing, departing and parked at the gates are now a mix of all four types (Prop 72, 320, 190, Heavy 350).
- The Prop 72 has its own propeller drone, whose pitch rises with power.
- The Heavy 350 gets a wide cockpit: on long phone screens the PFD and ND are 25% wider.
- Planes unlock by rank:
  - The Prop 72 and 320 are always open.
  - The Jet 190 opens after 3 passenger flights or the whole Flying School.
  - The Heavy 350 opens after 6 flights or the Landing lesson.
  - Settings has an "Unlock all planes" switch.

**Landing & Emergencies** (new lessons 16-19, open after the Takeoff lesson)
- **Fly a Circuit**: take off, fly a rectangle around the airport at 1500 ft (upwind, crosswind, downwind, base, final) and land on the same runway. The legs are on the map and the check line shows the leg.
- **Go Around**: the tower blocks the runway on short final. Full thrust, nose up, gear up, climb thrust, flaps up, climb to 3000 ft.
- **Engine Failure on Takeoff**: the left engine stops at V1. Keep straight, lift off, gear up and climb at V2+10.
- **Crosswind Landing**: 15 kt from the left. You crab on final and straighten up in the flare. The ND shows "Crosswind 13 kt from the left" on every approach.
- A go-around on a passenger flight (TOGA on the approach, or a tower call) now brings you around the airport in a circuit for another try.
- "Surprises" setting (off by default): a passenger flight may give you a go-around call or an engine failure.

**After-flight review** (debrief, "See my flight")
- A map of your track, coloured by phase, with markers for lift-off, touchdown, go-around and examiner notes.
- A height chart against the ideal profile, with speed as a second line.
- A score for each phase: lane keeping, speed band, gentle climbs and turns, glide path, line-up and touchdown.
- One tip for your weakest phase (tips are in `data/review.json`).
- Your best review score is shown on the lesson and flight cards.

**More places to fly**
- **Gull Island (GUL)**: a 1600 m strip out at sea, too short for the 320 and 350.
- New flights:
  - *Island Hop* and *Sunset over the Sea* (Prop 72 / Jet 190);
  - *Heavy Night Run* (Heavy 350);
  - *Break Out of the Cloud* (cloud from 800 to 2500 ft, rain).
- Flights marked for certain planes say so, and they are locked for the others.
- Free Flight has pickers for the airport, the time (day, sunset, night) and the weather (clear, rain, low cloud, crosswind).
- Rain makes the runway wet, so the brakes grip about 40% less.
- The autopilot can now catch the glide path from above after a late turn onto final.

## Flying School, a calm stick and three new planes (v4.4)

**Easier to fly after takeoff**
- **Easy stick** (Beginner; can be switched off in Settings). Where you hold the stick is what the plane does: halfway up = climb about 1000 ft/min, a little right = a gentle right turn (up to 25°). Let go and the plane holds its height and flies wings level. Holding the stick no longer keeps pitching the nose up, so you cannot over-climb.
- **The ring no longer chases you.** The green ring on the stick pad now shows the command ("climb 1500 ft/min, turn right"). It only moves when the plan changes, so it stays still while you move the handle into it. The same words appear on the PFD, for example "CLIMB 1500 · TURN RIGHT", together with a magenta target speed and a cyan target climb marker.
- **Speed helper.** After takeoff (above 400 ft, wheels up) autothrust takes over the thrust and holds a safe speed for each flap setting. If you move the thrust lever yourself it lets go, with a message. Beginners are also protected: the nose stays between +20° and −15°, and near the top speed the plane gently raises its nose.
- **Too fast?** The coach now says to bring the thrust to idle, and if that is not enough, to pull the speed brake.

**Flying School: one skill at a time.** Eight short lessons (1–3 minutes) start in the air, between the takeoff and landing lessons:
straight and level, climb and level off, turns, speed control, follow the pink line, go down and level off, line up with the runway, follow the glide path.
Each step shows a live "how am I doing" line (for example "Height 4920 ft - target 5000 ✓") and a hold timer.

**One goal at a time on a trip.** A phase card shows TAKEOFF → CLIMB → JOIN ROUTE → CRUISE → GO DOWN → LINE UP → GLIDE → LAND, with one plain sentence ("Climb to 8000 ft - 5200 now"). The map shows "0.8 km LEFT of line". On final the PFD says TOO HIGH / ON PATH / TOO LOW. At 500 ft there is a stable-approach check, and it suggests a go-around if something is wrong.

**Full servicing (fixes)**
- Climb thrust can no longer push the plane past its top speed in level flight.
- The thrust comes back to CL at 800 ft.
- Trim holds 1 g when you let go, so the nose no longer creeps up.
- The rotation target is 10°.
- Nose-wheel steering is calmer at speed.
- The real runway heading is used everywhere.
- Reverse thrust no longer cancels the spoilers or autobrake, stows itself, and cannot push you backwards.
- A failed engine can be shut off and restarted.
- Starter timeout and hot-start detection.
- Autothrust: smooth altitude capture, V/S captures the set height, autothrust disconnects on the ground and at the flare ("Retard"), no wind-up.
- The autopilot crabs into the wind and lets go when you move the stick.
- Waypoints count as passed when you are abeam them, and the route follows the line between waypoints (no more circling).
- Rewind and go-around reset correctly.

**Three new planes - open the HANGAR.** Same controls and hand gestures on every plane; only the size, speed and cockpit look change.

| Plane | Type | Why fly it | Cockpit |
|---|---|---|---|
| Cadet Prop 72 (SC-T72) | high-wing twin turboprop, T-tail | slowest and most forgiving, best for beginners (top 250 kt, lands at about 107 kt) | **Classic**: round speed and height dials, warm grey panel, TQ/ITT engine gauges |
| Cadet 320 (SC-320) | narrow-body twin jet | the all-rounder used by the lessons | Standard |
| Cadet Jet 190 (SC-190) | regional jet, rear engines, T-tail | quick and nimble, rolls fast | **Compact**: dark blue panel |
| Cadet Heavy 350 (SC-350) | wide-body long-range twin, 6-wheel main gear | heavy, stable and slow to react | **Wide**: EICAS page with tanks, doors and cabin; autothrust always comes on after takeoff |

Each plane is defined in `data/aircraft.json`:
- wing, mass, thrust, limits, flap speeds, handling, engine type, seats, fuel and 3D shape;
- passenger flights scale their passengers and fuel to the chosen plane;
- the main lessons always use the Cadet 320, and the Flying School uses the plane chosen in the Hangar.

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
data/aircraft.json                  the four planes: airframe, limits, handling, engines, 3D shape, cockpit theme
tests/                              headless test suite + screenshot renderer
```

Lessons are data: each step has instructor text, the control to highlight and a condition
(a Godot `Expression` over `s` = systems, `f` = flight model, `w` = flight scene, `ap` = autopilot).

## Running
1. Install [Godot 4.3](https://godotengine.org/download) (standard build).
2. Open `project.godot` and press Play. On desktop the mouse acts as one finger.

## Free version and Full Pilot (v4.11)
SkyCadet is free to download. The **free tier** covers:
- lessons 1-4 (cockpit, start-up, taxi, take-off);
- the first mission;
- the SC-320;
- free flight by day in clear weather.

A one-time in-app purchase, **Full Pilot** (product id `full_pilot_2`), unlocks everything else:
- all lessons, missions and challenges;
- every plane;
- sunset/night, rain, low cloud and crosswind.

The daily challenge stays free. Locked cards show **★ FULL PILOT** and open the shop page (menu → ★ Full Pilot), which has Buy and Restore purchase.

- `scripts/core/store.gd` (autoload `Store`) talks to the Google Play Billing plugin (`GodotGooglePlayBilling` singleton, plugin 2.0.0):
  - buys the product;
  - acknowledges it, otherwise Google refunds it after 3 days;
  - restores it and handles pending purchases.

  The unlock is removed if Play reports the purchase was refunded.
- Without the plugin (desktop, the debug APK), a **debug build** offers "Unlock for testing". A release build without the plugin only explains that Google Play is needed.
- `GameState.premium_locked(kind, id)` holds the free/paid rules. Change the `FREE_*` lists there to move content between tiers.

### Putting it on Google Play (things only you can do)
1. Create a Google Play developer account (one-time $25) at play.google.com/console.
2. Create an **upload key** once and keep it safe:
   `keytool -genkeypair -v -keystore skycadet-upload.keystore -alias skycadet -keyalg RSA -keysize 2048 -validity 10000`.
   Use the same password for the store and the key, because Godot takes one password.
3. Add these GitHub repository secrets (Settings → Secrets and variables → Actions):
   - `SKYCADET2_KEYSTORE_BASE64`: the output of `base64 -w0 skycadet-upload.keystore`;
   - `SKYCADET2_KEY_ALIAS`: e.g. `skycadet`;
   - `SKYCADET2_KEY_PASSWORD`.

   Push again. The **SkyCadet2-play-aab** artifact is now `SkyCadet2-play.aab`. Without the secrets you get `SkyCadet2-play-TEST-SIGNED.aab`, which Play will not accept.
4. In Play Console:
   1. Create the app, package `com.skycadet.premium`, and opt in to Play App Signing.
   2. Upload the AAB to **Internal testing**. An app must have one upload before you can add products.
   3. Under Monetize → In-app products, create `full_pilot_2`, set its price and activate it.
5. Add yourself as a **license tester** (Settings → License testing) to test purchases for free. Install the app from the internal-testing link, not the debug APK. Billing only works on apps installed from Play.
6. Before production, fill in:
   - the store listing (screenshots: `tests/screenshots.tscn`);
   - the content rating and data safety (no data collected);
   - a privacy-policy URL;
   - the target audience.

   The version code is the CI run number, so every upload is higher than the last.

## Menu touch scrolling (v4.11)
- You can drag the menu lists from anywhere, including from cards, buttons and Settings toggles. A short tap still presses. Once the finger moves more than 14 px, the touch becomes a scroll and the button no longer fires.
- A flick glides on after the finger lifts, at any frame rate. The scrollbar is finger-sized.
- A new page opens at the top. Tapping an option keeps Settings and Free Flight where they were.
- The 3D backdrop follows the graphics quality: sun shadows only on High; 3D resolution and AA come from Settings.
- `main_menu.gd` `_input` and `_scroll_step` handle this. The test is `test_menu_scroll`.

## QA round fixes (v4.12)
Four QA testers played the whole game. Their combined list, with what was fixed and how it was checked, is in [QA_REPORT.md](QA_REPORT.md). The main changes:
- **Go-arounds:**
  - always end;
  - re-route onto a new circuit;
  - the autopilot drops the old localizer/glideslope.
- **Far too high on final:** the coach offers a new circuit (`r_too_high_circuit`).
- **Engine out:** a V2 climb coach step and a warning when fuel is cut in flight. Windmilling engines relight when the fuel comes back on.
- **Lessons:**
  - S4 works in every plane, and the speed helper stops when the step changes;
  - DO IT FOR ME is offered again on steps with more than one action;
  - fair spawns and placards;
  - control names follow the plane (POWER/TO/yoke);
  - the hand gesture matches the green ring.
- **Traffic:**
  - after one go-around the player gets priority;
  - AI planes hold short of a waiting player;
  - AI go-arounds stay clear of the player.
- **Scoring:**
  - Max G counts only in the air;
  - impacts are classified properly (terrain, ditching, gear-up);
  - no penalties after a crash;
  - a failed challenge can't show a perfect review;
  - line-up is scored only on the real final;
  - the daily challenge gives double XP once a day and keeps the challenge's own time and weather.
- **World:**
  - open sea beyond the map, with a MAP EDGE caution;
  - Normal assist limits the bank to about 67° and recovers a spiral dive (wings level, then pull).
- **App:**
  - the Android BACK button goes home in the menu and pauses in flight;
  - the rank text wraps;
  - the ATC strip moves clear of the landing guide;
  - the pause menu fits the screen;
  - reset progress asks twice and keeps Full Pilot;
  - the free-version text is clearer;
  - mission cards show the real passenger count.
- The test is `test_qa_fixes`. The scenario play-throughs are listed in QA_REPORT.md.

## Autoland and landing fixes (v4.13)
Landings with the autopilot left on used to end firm, hard or off the runway in missions, free flight and challenges. The lessons hid this, because they always have you turn the autopilot off at 350 ft.

What went wrong:
- **No flare:** the autopilot flew the glide path straight into the runway at about −600 to −800 fpm.
- **Glide-path maths near the runway:** it used the *angle* to the glideslope antenna, 300 m past the threshold. That angle grows without limit as the plane gets close (and flips past the antenna), so the autopilot pushed the nose down hard right at the threshold.
- **Nothing on the ground:** the autopilot dropped out at touchdown, so nobody steered or braked, and the heavy could roll off the paved surface.
- **Coach:**
  - it told you to turn autothrust back on at 20 ft, after the "Retard";
  - with the autopilot off, the DO IT FOR ME flare started at a fixed 40 ft even when coming down fast.

What it does now:
- **Autoland:** with LOC and G/S captured, the autopilot lands the plane by itself. The flight-mode annunciator (FMA) on the PFD shows each phase:
  1. **LAND** (below 400 ft): follows the glide path on the *height* error, with a gain that stops growing near the runway, and only calm corrections below 200 ft. It never dives onto the path when near the flap or gear speed limit.
  2. **FLARE:** starts at the plane's `flare_ft` (`aircraft.json`: 320 40 ft, T72 30, 190 35, 350 50), or higher when sinking fast (about 5 s before the wheels touch).
     - The sink eases to about −140 fpm.
     - The rudder lines the nose up with the runway (de-crab), and the wings stay nearly level.
     - The pitch never goes past the tail-strike angle minus 2°. Planes that already fly the final nose-high (the 190 and the T72) hold or add a little thrust instead.
     - The thrust goes to idle just before touchdown. TOGA still works for a go-around.
  3. **ROLL OUT:** lowers the nose, steers the centre line with the rudder and brakes. Below about 6 kt the autopilot switches off: "Autoland complete - you have control".
- Any stick input over 0.3 still disconnects the autopilot, as before.
- **Coach:**
  - outside lessons, "turn the AP off" is now a hint, "Autoland: …", so the player chooses autoland or hand-flying. Lessons still teach the hand landing.
  - "Let it control speed too (A/THR)" and "The autopilot is flying" no longer appear on short final.
- **Hand-flown landings (DO IT FOR ME):**
  - the flare starts higher when sinking fast (`flare_ft()` in `flight.gd`, also used by the `s_flare` coach step) and stays latched;
  - the flight director only makes small corrections below 200 ft.
- **SC-T72 approach lesson:** the "slow down" and flap speeds follow the plane's flap limits (`{f1_spd}`/`{f2_spd}` tokens, `set_spd_flap`). "Flaps full" only selects as much flap as the speed allows. This removes the flap-placard penalty.
- **Taxi in after a long rollout:** if the plane rolls past the runway exit picked at 60 kt, the green line moves to the next exit ahead. It no longer turns around across the grass.
- **Test:** `test_autoland` checks all 4 planes in calm air and in a gusty crosswind:
  - the modes run GS → FLARE → ROLLOUT;
  - touchdown is gentler than −420 fpm, 150–850 m past the threshold and within 6 m of the centre line;
  - the plane stops on the runway.

  The QA harnesses take `KEEP_AP=1`, a pilot who never turns the autopilot off.

## Building the Android APK
**From the Godot editor:** Editor → Manage Export Templates → download 4.3 templates. Then set
up the Android SDK, a JDK 17 and a debug keystore in Editor Settings → Export → Android
([guide](https://docs.godotengine.org/en/4.3/tutorials/export/exporting_for_android.html)).
Then Project → Export → **Android** → Export Project (`export/SkyCadet.apk`).

**From GitHub Actions:** the workflow `.github/workflows/skycadet2-android.yml` runs the tests
and builds a debug APK (**SkyCadet2-debug-apk**), which you can download from the run's artifacts. The
`play-release` job builds the billing plugin from source and the signed Google Play AAB (**SkyCadet2-play-aab**, preset "Android Play",
gradle build with the billing plugin; see above).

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
