class_name AudioManager
extends Node
## Procedural sound: turbofan rumble and whine that follow N1/N2, wind and runway rumble,
## master warning / caution chimes, stall cricket, autopilot disconnect, cabin chime.
## v4.8: the "real flight deck" layer - switch clicks, lever detents, the gear motor and its
## thunk, airflow roar from the gear / flaps / spoilers, touchdown thump and tyre chirp,
## runway joints, the avionics fan when the battery is on, radio key click and squelch.
## Voice callouts and ATC use the device's text-to-speech engine when available.

const MIX_RATE := 22050.0

var w
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _phase_whine := 0.0
var _phase_fan := 0.0
var _phase_alert := 0.0
var _phase_prop := 0.0
var prop_hz := 0.0          # propeller blade-pass frequency (0 for jets)
var _lp := 0.0
var _lp2 := 0.0
var _tones: Array = []          # queue of [freq, duration, volume]
var _tone_t := 0.0
var _voices: PackedStringArray = []
var _voice_id := ""
var _speech_queue: Array = []
var enabled := true
var voice_enabled := true
## Short one-shot sounds that play on top of each other (at most MAX_ONESHOTS):
## {"d": delay, "t": time, "dur", "f0", "f1", "vol", "noise", "ph", "lp"}.
var _oneshots: Array = []
const MAX_ONESHOTS := 6
# Environment set by set_env() (all 0 by default, so tests that only call set_mix hear no change).
## Per-plane engine character (data/aircraft.json "sound"): pitch of the whine and the fan,
## loudness in the cockpit, and the slow "beat" of two propellers turning at slightly
## different speeds (turboprop).
var profile := {"whine": 1.0, "fan": 1.0, "vol": 1.0, "beat": 0.0}
var _beat_ph := 0.0
var beat_hz := 0.0
var e_gear := 0.0        # gear down and in the airflow 0..1
var e_flaps := 0.0       # flaps out 0..1
var e_spoilers := 0.0    # spoilers up 0..1
var e_avionics := 0.0    # battery on: avionics cooling fan 0..1
var e_flap_motor := 0.0  # flap motor running 0..1
var _phase_hum := 0.0
var _phase_motor := 0.0
var _lp_os := 0.0
# Event detection (in _process only).
var _was_ground := true
var _prev_vs := 0.0
var _prev_gear := -1.0
var _gear_moving := false
var _prev_flaps := 0.0
var _rolled := 0.0
var _next_bump := 30.0


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.15
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	_player.volume_db = -6.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback()
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		_voices = DisplayServer.tts_get_voices_for_language("en")
		if _voices.size() > 0:
			_voice_id = _voices[0]


func say(text: String, urgent := false) -> void:
	if not voice_enabled or _voice_id == "" or text == "":
		return
	if urgent:
		DisplayServer.tts_stop()
	DisplayServer.tts_speak(text, _voice_id, 70, 1.0, 1.05, 0, urgent)


func say_atc(text: String) -> void:
	# Radio feel: a key click and a short burst of static before, the squelch tail after.
	if enabled and text != "":
		radio_key(text.length() * 0.068 + 0.4)
	if not voice_enabled or _voice_id == "":
		return
	var v := _voice_id if _voices.size() < 2 else _voices[1]
	DisplayServer.tts_speak(text, v, 60, 0.95, 1.15)


func chime(kind: String) -> void:
	match kind:
		"warning":
			for i in 3:
				_tones.append([880.0, 0.12, 0.35]); _tones.append([660.0, 0.12, 0.35])
		"caution":
			_tones.append([1000.0, 0.25, 0.3])
		"ap_off":
			for i in 3:
				_tones.append([1200.0, 0.08, 0.3]); _tones.append([900.0, 0.08, 0.3]); _tones.append([700.0, 0.1, 0.3])
		"cabin":
			# Real cabin "ding-dong": two soft bell tones that ring out.
			oneshot(1320.0, 1320.0, 1.1, 0.16, 0.0)
			oneshot(1050.0, 1050.0, 1.4, 0.16, 0.0, 0.42)
		"thunder":
			for i in 6:
				_tones.append([45.0 + i * 7.0, 0.18, 0.35 - i * 0.04])
		"impact":
			# Deep crunch and rumble (the limiter keeps it speaker-safe).
			_tones.append([62.0, 0.25, 0.55]); _tones.append([48.0, 0.45, 0.5]); _tones.append([38.0, 0.7, 0.4])
			for i in 5:
				_tones.append([30.0 + i * 4.0, 0.2, 0.3 - i * 0.05])
		"click":
			# A real switch: a sharp tick with a little body, not a beep.
			oneshot(2600.0, 1800.0, 0.022, 0.30, 0.85)
			oneshot(220.0, 160.0, 0.035, 0.16, 0.2)
		"stall":
			for i in 4:
				_tones.append([3200.0, 0.05, 0.25]); _tones.append([0.0, 0.05, 0.0])


## Queue a one-shot sound: a pitch slide f0 -> f1 (Hz), mixed with filtered noise (0..1),
## that fades out over dur seconds, starting after delay seconds.
func oneshot(f0: float, f1: float, dur: float, vol: float, noise := 0.0, delay := 0.0) -> void:
	if not enabled:
		return
	if _oneshots.size() >= MAX_ONESHOTS:
		_oneshots.pop_front()
	_oneshots.append({"d": delay, "t": 0.0, "dur": dur, "f0": f0, "f1": f1, "vol": vol, "noise": noise, "ph": 0.0})


## Named hardware sounds.
func sfx(kind: String, amount := 1.0) -> void:
	match kind:
		"detent":       # a lever dropping into a gate
			oneshot(140.0, 90.0, 0.06, 0.28, 0.35)
			oneshot(1800.0, 1200.0, 0.015, 0.14, 0.9)
		"gear_lever":   # pull the gear handle out, move it, let it snap in
			oneshot(1600.0, 1000.0, 0.02, 0.2, 0.9)
			oneshot(110.0, 80.0, 0.12, 0.35, 0.3, 0.05)
		"gear_thunk":   # the gear locking (or the doors closing)
			oneshot(75.0, 50.0, 0.3, 0.45 * amount, 0.4)
		"touchdown":    # main wheels: a thump (heavier for a firm landing) and a tyre chirp
			var k := clampf(amount, 0.2, 1.0)
			oneshot(110.0, 60.0, 0.35, 0.3 + 0.35 * k, 0.35)
			oneshot(2400.0, 1500.0, 0.10 + 0.08 * k, 0.12 + 0.12 * k, 0.95)
			oneshot(2100.0, 1400.0, 0.08, 0.10 * k, 0.95, 0.07)
		"nose":         # the nose wheel coming down
			oneshot(90.0, 60.0, 0.22, 0.3, 0.4)
		"bump":         # a runway / taxiway joint
			oneshot(70.0, 48.0, 0.09, 0.12 + 0.18 * clampf(amount, 0.0, 1.0), 0.5)


## Radio: the key click and a short static burst, then the squelch tail after `talk` seconds.
func radio_key(talk: float) -> void:
	oneshot(3200.0, 2600.0, 0.018, 0.22, 0.9)
	oneshot(0.0, 0.0, 0.22, 0.06, 1.0)
	oneshot(0.0, 0.0, 0.16, 0.07, 1.0, clampf(talk, 0.5, 9.0))
	oneshot(2800.0, 2400.0, 0.015, 0.15, 0.9, clampf(talk, 0.5, 9.0) + 0.16)


## Airflow and flight-deck environment (see the e_* variables).
func set_env(gear: float, flaps: float, spoilers: float, avionics: float, flap_motor := 0.0) -> void:
	e_gear = gear; e_flaps = flaps; e_spoilers = spoilers; e_avionics = avionics; e_flap_motor = flap_motor


## Propeller blade-pass frequency for a 6-blade prop: rpm rises from about 750 at idle to 1200.
static func prop_blade_hz(n1: float) -> float:
	var rpm := 0.0 if n1 < 5.0 else lerpf(750.0, 1200.0, clampf((n1 - 20.0) / 80.0, 0.0, 1.0))
	return rpm * 6.0 / 60.0


## Engine sound style (Settings): 0 SIMPLE (the original sound), 1 LOUDER (higher, broader,
## louder whine that drags down slowly when the thrust comes back).
const SOUND_NAMES := ["Simple", "Louder"]
## Speaker safety for LOUDER: everything goes through a soft limiter and never exceeds this
## peak (about -1.4 dBFS); deep bass below ~70 Hz is filtered out so phone speakers don't
## over-travel; the player volume is never raised above 0 dB.
const PEAK_CEILING := 0.85
const LOUDER_DB := -3.0
const SIMPLE_DB := -6.0

var sound_mode := 0
# Current mix (set each frame, read per sample).
var m_eng := 0.0
var m_whine := 300.0
var m_fan := 40.0
var m_prop := 0.0
var m_wind := 0.0
var m_rumble := 0.0
var m_apu := 0.0
var m_power := 0.0
var whine_hz_s := 0.0           # LOUDER: smoothed whine pitch (the "drag" from high to low)
var fan_hz_s := 0.0
var _lp_r := 0.0                # second noise channel (stereo width)
var _hp_l := 0.0
var _hp_r := 0.0
var _hp_in_l := 0.0
var _hp_in_r := 0.0
var _phase_whine_r := 0.0
var _phase_whine2 := 0.0
var _phase_buzz := 0.0


func _process(_dt: float) -> void:
	if _playback == null or w == null:
		return
	sound_mode = int(GameState.settings.get("engine_sound", 0))
	_player.volume_db = LOUDER_DB if sound_mode == 1 else SIMPLE_DB
	var fm: FlightModel = w.fm
	var sys: AircraftSystems = w.sys
	var n1: float = (sys.engines[0].n1 + sys.engines[1].n1) * 0.5
	var n2: float = (sys.engines[0].n2 + sys.engines[1].n2) * 0.5
	var cockpit: bool = w.camera.mode == "COCKPIT"
	set_mix(n1, n2, sys.apu_n / 100.0, cockpit, sys.engine_kind == "turboprop", fm.ias_kt, fm.gs_kt, fm.on_ground)
	beat_hz = 0.6 + absf(sys.engines[0].n1 - sys.engines[1].n1) * 0.15
	_events(fm, sys, _dt)
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	var buf := PackedVector2Array()
	buf.resize(frames)
	for i in frames:
		buf[i] = next_frame()
	_playback.push_buffer(buf)


## Watch the plane for the moments a pilot hears: touchdown, nose wheel, runway joints,
## the gear travelling and locking, the flaps running, the avionics fan.
func _events(fm: FlightModel, sys: AircraftSystems, dt: float) -> void:
	var battery: bool = sys.battery
	var flap_frac := clampf(fm.flaps_deg / 30.0, 0.0, 1.0)
	var flap_run := 1.0 if absf(fm.flaps_deg - _prev_flaps) > 0.001 else 0.0
	_prev_flaps = fm.flaps_deg
	var airflow := clampf(fm.ias_kt / 160.0, 0.0, 1.0)
	set_env(fm.gear_pos * airflow, flap_frac * airflow, fm.spoilers * airflow, 1.0 if battery else 0.0, flap_run)
	if dt <= 0.0:
		return
	# Gear: the lever, the motor (in the airflow it is loud) and the lock thunk.
	if _prev_gear < 0.0:
		_prev_gear = fm.gear_pos
	var moving := absf(fm.gear_pos - _prev_gear) > 0.0001
	if moving and not _gear_moving:
		sfx("gear_lever")
		oneshot(160.0, 190.0, 5.5, 0.05, 0.6, 0.15)
	elif _gear_moving and not moving and (fm.gear_pos <= 0.001 or fm.gear_pos >= 0.999):
		sfx("gear_thunk", 1.0 if fm.gear_pos > 0.5 else 0.6)
	_gear_moving = moving
	_prev_gear = fm.gear_pos
	# Touchdown and runway joints.
	if fm.on_ground and not _was_ground and fm.gs_kt > 30.0:
		sfx("touchdown", clampf(-_prev_vs * 196.85 / 600.0, 0.0, 1.0))
		oneshot(90.0, 60.0, 0.22, 0.3, 0.4, 1.6)   # the nose wheel follows
	_was_ground = fm.on_ground
	_prev_vs = fm.vel.y
	if fm.on_ground and fm.gs_kt > 8.0:
		_rolled += fm.gs_kt * 0.5144 * dt
		if _rolled > _next_bump:
			_rolled = 0.0
			_next_bump = randf_range(25.0, 60.0)
			sfx("bump", fm.gs_kt / 140.0)


## Mix parameters from the engines and the airflow (separate so tests can drive it).
func set_mix(n1: float, n2: float, apu: float, cockpit: bool, prop: bool, ias_kt: float, gs_kt: float, on_ground: bool) -> void:
	var eng_vol := clampf(n2 / 60.0, 0.0, 1.0) * (0.10 if cockpit else 0.3) + clampf((n1 - 20.0) / 80.0, 0.0, 1.0) * (0.12 if cockpit else 0.35)
	var whine_f: float = 300.0 + n2 * 22.0
	# Turboprop: a deep propeller buzz (6 blades, about 1000-1200 rpm at power), little whine.
	prop_hz = prop_blade_hz(n1) if prop else 0.0
	var prop_vol := (clampf(n2 / 60.0, 0.0, 1.0) * (0.12 if cockpit else 0.3) * (0.4 + 0.6 * clampf(n1 / 100.0, 0.0, 1.0))) if prop else 0.0
	var fan_f: float = 40.0 + n1 * 1.6
	var wind_vol := clampf(ias_kt / 300.0, 0.0, 1.0) * (0.22 if cockpit else 0.12)
	var rumble := (clampf(gs_kt / 140.0, 0.0, 1.0) * 0.25) if on_ground else 0.0
	var apu_vol := apu * 0.06
	if not enabled:
		eng_vol = 0.0; wind_vol = 0.0; rumble = 0.0; apu_vol = 0.0; prop_vol = 0.0
	if prop:
		eng_vol *= 0.45
	var power := clampf((n1 - 20.0) / 80.0, 0.0, 1.0)
	if sound_mode == 1:
		# LOUDER: a higher, brighter whine that is much more present, plus a fan "buzz-saw" at high thrust.
		whine_f = 520.0 + n2 * 34.0
		fan_f = 60.0 + n1 * 2.2
		eng_vol *= 1.7
	whine_f *= float(profile.get("whine", 1.0))
	fan_f *= float(profile.get("fan", 1.0))
	eng_vol *= float(profile.get("vol", 1.0))
	m_eng = eng_vol; m_whine = whine_f; m_fan = fan_f; m_prop = prop_vol
	m_wind = wind_vol; m_rumble = rumble; m_apu = apu_vol; m_power = power


## One stereo sample of the engine, wind and alert sounds.
func next_frame() -> Vector2:
	var eng := m_eng
	var noise := randf() * 2.0 - 1.0
	_lp = _lp + (noise - _lp) * 0.08        # low-passed noise: rumble / wind
	_lp2 = _lp2 + (noise - _lp2) * 0.02
	var whine_f := m_whine
	var fan_f := m_fan
	var loud := sound_mode == 1
	if loud:
		# The pitch follows the engine slowly - quick to rise, slow to fall - so a thrust cut
		# is heard as a long falling "drag" from high to low, like a real jet spooling down.
		if whine_hz_s <= 0.0:
			whine_hz_s = whine_f
			fan_hz_s = fan_f
		var k_w := 1.0 / ((0.6 if whine_f > whine_hz_s else 2.4) * MIX_RATE)
		whine_hz_s += (whine_f - whine_hz_s) * k_w
		fan_hz_s += (fan_f - fan_hz_s) * k_w
		whine_f = whine_hz_s
		fan_f = fan_hz_s
	_phase_whine = fmod(_phase_whine + whine_f / MIX_RATE, 1.0)
	_phase_fan = fmod(_phase_fan + fan_f / MIX_RATE, 1.0)
	var sample := 0.0
	sample += _lp * eng * 2.0 + sin(_phase_fan * TAU) * eng * 0.35
	sample += sin(_phase_whine * TAU) * eng * 0.06
	var prop_vol := m_prop
	if prop_vol > 0.0:
		_phase_prop = fmod(_phase_prop + prop_hz / MIX_RATE, 1.0)
		# Blade-pass sawtooth plus its 2nd harmonic: the classic turboprop drone.
		var beat := float(profile.get("beat", 0.0))
		var bmod := 1.0
		if beat > 0.0:
			# Two props never turn at exactly the same speed: a slow "wow-wow" throb.
			_beat_ph = fmod(_beat_ph + maxf(beat_hz, 0.6) / MIX_RATE, 1.0)
			bmod = 1.0 - beat * 0.35 * (0.5 + 0.5 * sin(_beat_ph * TAU))
		sample += ((_phase_prop * 2.0 - 1.0) * 0.6 + sin(_phase_prop * TAU * 2.0) * 0.4) * prop_vol * bmod
	sample += _lp * m_wind * 1.5
	sample += _lp2 * m_rumble * 4.0
	sample += sin(_phase_whine * TAU * 2.7) * m_apu
	if enabled:
		# Airflow roar from things hanging in the wind, the avionics fan, the flap motor.
		var drag := e_gear * 0.9 + e_flaps * 0.4 + e_spoilers * 0.8
		if drag > 0.0:
			sample += (_lp - _lp2) * drag * 0.35 + _lp2 * e_spoilers * 1.2
		if e_avionics > 0.0:
			_phase_hum = fmod(_phase_hum + 410.0 / MIX_RATE, 1.0)
			sample += noise * 0.006 * e_avionics + sin(_phase_hum * TAU) * 0.002 * e_avionics
		if e_flap_motor > 0.0:
			_phase_motor = fmod(_phase_motor + 380.0 / MIX_RATE, 1.0)
			sample += sin(_phase_motor * TAU) * 0.018 * e_flap_motor + _lp * 0.05 * e_flap_motor
	# Alert tones.
	var tone_s := 0.0
	if not _tones.is_empty():
		var tone: Array = _tones[0]
		_phase_alert = fmod(_phase_alert + float(tone[0]) / MIX_RATE, 1.0)
		tone_s = (1.0 if _phase_alert < 0.5 else -1.0) * float(tone[2]) * 0.5 if tone[0] > 0.0 else 0.0
		_tone_t += 1.0 / MIX_RATE
		if _tone_t >= tone[1]:
			_tone_t = 0.0
			_tones.pop_front()
	if not _oneshots.is_empty():
		tone_s += _mix_oneshots(noise)
	if not loud:
		sample = clampf(sample + tone_s, -1.0, 1.0)
		return Vector2(sample, sample)
	# ---- LOUDER: broader stereo whine, harmonics and buzz-saw, then speaker protection.
	var left := sample
	var right := sample
	_lp_r = _lp_r + ((randf() * 2.0 - 1.0) - _lp_r) * 0.08
	right += (_lp_r - _lp) * eng * 1.2                      # different roar in each ear = wider
	_phase_whine_r = fmod(_phase_whine_r + whine_f * 1.007 / MIX_RATE, 1.0)
	_phase_whine2 = fmod(_phase_whine2 + whine_f * 1.5 / MIX_RATE, 1.0)
	var w_amp := eng * 0.22
	left += sin(_phase_whine * TAU) * w_amp + sin(_phase_whine2 * TAU) * w_amp * 0.35
	right += sin(_phase_whine_r * TAU) * w_amp + sin(_phase_whine2 * TAU) * w_amp * 0.35
	var power := m_power
	if power > 0.5:
		_phase_buzz = fmod(_phase_buzz + fan_f * 3.0 / MIX_RATE, 1.0)
		var buzz := (_phase_buzz * 2.0 - 1.0) * eng * 0.18 * (power - 0.5) * 2.0
		left += buzz
		right += buzz
	# High-pass (about 70 Hz): no deep bass the small speaker cannot move safely.
	var a := 0.98
	_hp_l = a * (_hp_l + left - _hp_in_l)
	_hp_in_l = left
	_hp_r = a * (_hp_r + right - _hp_in_r)
	_hp_in_r = right
	return Vector2(protect(_hp_l + tone_s), protect(_hp_r + tone_s))


func _mix_oneshots(noise: float) -> float:
	var out := 0.0
	var step := 1.0 / MIX_RATE
	_lp_os += (noise - _lp_os) * 0.35
	var i := 0
	while i < _oneshots.size():
		var o: Dictionary = _oneshots[i]
		if o.d > 0.0:
			o.d -= step
			i += 1
			continue
		var k: float = o.t / o.dur
		if k >= 1.0:
			_oneshots.remove_at(i)
			continue
		var f: float = lerpf(o.f0, o.f1, k)
		o.ph = fmod(o.ph + f * step, 1.0)
		var env: float = minf(o.t / 0.002, 1.0) * (1.0 - k) * (1.0 - k)
		var tone: float = sin(o.ph * TAU) if f > 0.0 else 0.0
		var nz: float = lerpf(_lp_os, noise, clampf(f / 3000.0, 0.0, 1.0))
		out += (tone * (1.0 - o.noise) + nz * o.noise) * o.vol * env
		o.t += step
		i += 1
	return out


## Soft limiter: smooth (no harsh clipping) and never above PEAK_CEILING.
static func protect(x: float) -> float:
	return tanh(x * 1.2) * PEAK_CEILING
