class_name AudioManager
extends Node
## Procedural sound: turbofan rumble and whine that follow N1/N2, wind and runway rumble,
## master warning / caution chimes, stall cricket, autopilot disconnect, cabin chime.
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
			_tones.append([660.0, 0.35, 0.25]); _tones.append([520.0, 0.5, 0.25])
		"thunder":
			for i in 6:
				_tones.append([45.0 + i * 7.0, 0.18, 0.35 - i * 0.04])
		"impact":
			# Deep crunch and rumble (the limiter keeps it speaker-safe).
			_tones.append([62.0, 0.25, 0.55]); _tones.append([48.0, 0.45, 0.5]); _tones.append([38.0, 0.7, 0.4])
			for i in 5:
				_tones.append([30.0 + i * 4.0, 0.2, 0.3 - i * 0.05])
		"click":
			_tones.append([2000.0, 0.015, 0.2])
		"stall":
			for i in 4:
				_tones.append([3200.0, 0.05, 0.25]); _tones.append([0.0, 0.05, 0.0])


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
	var frames := _playback.get_frames_available()
	for i in frames:
		_playback.push_frame(next_frame())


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
		sample += ((_phase_prop * 2.0 - 1.0) * 0.6 + sin(_phase_prop * TAU * 2.0) * 0.4) * prop_vol
	sample += _lp * m_wind * 1.5
	sample += _lp2 * m_rumble * 4.0
	sample += sin(_phase_whine * TAU * 2.7) * m_apu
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


## Soft limiter: smooth (no harsh clipping) and never above PEAK_CEILING.
static func protect(x: float) -> float:
	return tanh(x * 1.2) * PEAK_CEILING
