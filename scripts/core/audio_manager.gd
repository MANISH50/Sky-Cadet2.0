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
		"click":
			_tones.append([2000.0, 0.015, 0.2])
		"stall":
			for i in 4:
				_tones.append([3200.0, 0.05, 0.25]); _tones.append([0.0, 0.05, 0.0])


## Propeller blade-pass frequency for a 6-blade prop: rpm rises from about 750 at idle to 1200.
static func prop_blade_hz(n1: float) -> float:
	var rpm := 0.0 if n1 < 5.0 else lerpf(750.0, 1200.0, clampf((n1 - 20.0) / 80.0, 0.0, 1.0))
	return rpm * 6.0 / 60.0


func _process(_dt: float) -> void:
	if _playback == null or w == null:
		return
	var fm: FlightModel = w.fm
	var sys: AircraftSystems = w.sys
	var n1: float = (sys.engines[0].n1 + sys.engines[1].n1) * 0.5
	var n2: float = (sys.engines[0].n2 + sys.engines[1].n2) * 0.5
	var apu := sys.apu_n / 100.0
	var cockpit: bool = w.camera.mode == "COCKPIT"
	var eng_vol := clampf(n2 / 60.0, 0.0, 1.0) * (0.10 if cockpit else 0.3) + clampf((n1 - 20.0) / 80.0, 0.0, 1.0) * (0.12 if cockpit else 0.35)
	var whine_f: float = 300.0 + n2 * 22.0
	# Turboprop: a deep propeller buzz (6 blades, about 1000-1200 rpm at power), little whine.
	var prop: bool = sys.engine_kind == "turboprop"
	prop_hz = prop_blade_hz(n1) if prop else 0.0
	var prop_vol := (clampf(n2 / 60.0, 0.0, 1.0) * (0.12 if cockpit else 0.3) * (0.4 + 0.6 * clampf(n1 / 100.0, 0.0, 1.0))) if prop else 0.0
	var fan_f: float = 40.0 + n1 * 1.6
	var wind_vol := clampf(fm.ias_kt / 300.0, 0.0, 1.0) * (0.22 if cockpit else 0.12)
	var rumble := (clampf(fm.gs_kt / 140.0, 0.0, 1.0) * 0.25) if fm.on_ground else 0.0
	var apu_vol := apu * 0.06
	if not enabled:
		eng_vol = 0.0; wind_vol = 0.0; rumble = 0.0; apu_vol = 0.0; prop_vol = 0.0
	if prop:
		eng_vol *= 0.45
	var frames := _playback.get_frames_available()
	for i in frames:
		var noise := randf() * 2.0 - 1.0
		_lp = _lp + (noise - _lp) * 0.08        # low-passed noise: rumble / wind
		_lp2 = _lp2 + (noise - _lp2) * 0.02
		_phase_whine = fmod(_phase_whine + whine_f / MIX_RATE, 1.0)
		_phase_fan = fmod(_phase_fan + fan_f / MIX_RATE, 1.0)
		var sample := 0.0
		sample += _lp * eng_vol * 2.0 + sin(_phase_fan * TAU) * eng_vol * 0.35
		sample += sin(_phase_whine * TAU) * eng_vol * 0.06
		if prop_vol > 0.0:
			_phase_prop = fmod(_phase_prop + prop_hz / MIX_RATE, 1.0)
			# Blade-pass sawtooth plus its 2nd harmonic: the classic turboprop drone.
			sample += ((_phase_prop * 2.0 - 1.0) * 0.6 + sin(_phase_prop * TAU * 2.0) * 0.4) * prop_vol
		sample += _lp * wind_vol * 1.5
		sample += _lp2 * rumble * 4.0
		sample += sin(_phase_whine * TAU * 2.7) * apu_vol
		# Alert tones.
		if not _tones.is_empty():
			var tone: Array = _tones[0]
			_phase_alert = fmod(_phase_alert + float(tone[0]) / MIX_RATE, 1.0)
			sample += (1.0 if _phase_alert < 0.5 else -1.0) * float(tone[2]) * 0.5 if tone[0] > 0.0 else 0.0
			_tone_t += 1.0 / MIX_RATE
			if _tone_t >= tone[1]:
				_tone_t = 0.0
				_tones.pop_front()
		sample = clampf(sample, -1.0, 1.0)
		_playback.push_frame(Vector2(sample, sample))
