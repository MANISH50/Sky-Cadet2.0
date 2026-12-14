extends Node
## Forked from RotorCadet (MANISH50/Helicopter-Stimulator) scripts/render/graphics.gd.
## The level is stored in GameState.settings.quality, so the Settings screen and the
## older Quality helper (scripts/core/quality.gd) read the same value.
## Autoload "Graphics": the quality level (0 Lite, 1 Medium, 2 High, 3 Ultra), the frame
## cap, the first-launch benchmark and the heat guard that steps down a level when the
## phone can no longer keep up.
##
## Levels (see README "Graphics levels"): render scale 0.7 / 0.8 / 0.9 / 1.0 (bilinear;
## FSR is desktop-only in Godot 4.3), FXAA / FXAA / MSAA 2x / MSAA 4x, sun shadows
## off / 1 / 2 / 4 cascades, and the world scripts scale trees, grass, water and particles.

signal level_changed(level: int)

const NAMES := ["Lite", "Medium", "High", "Ultra"]
const ABOUT := [
	"For older phones: simpler water, fewer trees, no grass, no sun shadows.",
	"Balanced: soft shadows near you, nearby grass, more trees.",
	"Recommended for most phones from 2020 on: sharp shadows, dense forests, grass and spray.",
	"For the fastest phones: full resolution, long shadows, the most trees and grass.",
]

var level: int:
	get: return clampi(int(GameState.settings.get("quality", 2)), 0, 3)
	set(v): GameState.settings["quality"] = clampi(v, 0, 3)
var fps60 := false
var auto_drop := true
var note := ""                   # last automatic change, shown once as a toast
var _slow := 0.0
var _bench := []
var _bench_on := false
var _measure_rid := RID()


func _ready() -> void:
	if int(GameState.settings.get("quality", -1)) < 0:
		level = guess_level()
		GameState.save_progress()
	fps60 = bool(GameState.settings.get("fps60", true))
	# Tests and play-through harnesses run headless: no frame cap, no heat guard.
	if DisplayServer.get_name() == "headless":
		auto_drop = false
	apply()


## A first guess from the graphics chip's name (the benchmark refines it).
static func guess_level() -> int:
	if DisplayServer.get_name() == "headless":
		return 2
	return level_for_gpu(RenderingServer.get_video_adapter_name(), OS.get_name())


static func level_for_gpu(adapter: String, os_name: String) -> int:
	var gpu := adapter.to_lower()
	var num := 0
	var digits := ""
	for ch in gpu:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif digits != "":
			break
	if digits != "":
		num = int(digits)
	if gpu.contains("adreno"):
		if num >= 730:
			return 3
		if num >= 640:
			return 2
		if num >= 610:
			return 1
		return 0
	if gpu.contains("mali"):
		if gpu.contains("mali-t"):
			return 0
		if gpu.contains("immortalis") or num >= 710:
			return 3
		if num >= 76 or num == 610:
			return 2
		if num >= 52:
			return 1
		return 0
	if gpu.contains("powervr") or gpu.contains("img"):
		return 0
	if gpu.contains("xclipse"):
		return 2
	if os_name in ["Windows", "macOS", "Linux"]:
		return 3 if not (gpu.contains("llvmpipe") or gpu.contains("lavapipe")) else 2
	return 1


func set_level(l: int, save := true) -> void:
	level = clampi(l, 0, 3)
	if save:
		GameState.save_progress()
	apply()
	level_changed.emit(level)


func set_fps60(on: bool) -> void:
	fps60 = on
	GameState.set_setting("fps60", on)
	apply()


func target_fps() -> int:
	return 60 if fps60 else 30


func apply() -> void:
	Engine.max_fps = 0 if _bench_on or DisplayServer.get_name() == "headless" else target_fps()
	apply_viewport(get_viewport())


func apply_viewport(vp: Viewport) -> void:
	if vp == null:
		return
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = [0.7, 0.8, 0.9, 1.0][level]
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][level]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if level <= 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 2048, 4096][level], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][level])
	vp.mesh_lod_threshold = [4.0, 2.0, 1.0, 0.75][level]


# ------------------------------------------------------------------ benchmark

func start_benchmark() -> void:
	_bench.clear()
	_bench_on = true
	var vp := get_viewport()
	_measure_rid = vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_measure_rid, true)
	apply()


## Call once per frame while the benchmark scene runs.
func sample_frame(dt: float) -> void:
	if not _bench_on:
		return
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_measure_rid)
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(_measure_rid) + RenderingServer.get_frame_setup_time_cpu()
	_bench.append([dt * 1000.0, gpu, cpu])


## Picks a level from the frames measured at High, saves it and returns it.
func finish_benchmark() -> int:
	_bench_on = false
	RenderingServer.viewport_set_measure_render_time(_measure_rid, false)
	var pick := pick_level(_bench, guess_level())
	set_level(pick)
	return pick


## The level for frames measured at High: [frame ms, GPU ms, CPU ms] per frame. The
## first 30% are skipped (shaders compiling, textures uploading); the slowest quarter of
## the rest decides. The result is at most one level above the chip-name guess.
static func pick_level(samples: Array, guess: int) -> int:
	if samples.size() < 30:
		return guess
	var tail := samples.slice(int(samples.size() * 0.3))
	var gpu_ms := []
	var frame_ms := []
	for s in tail:
		gpu_ms.append(float(s[1]))
		frame_ms.append(float(s[0]))
	gpu_ms.sort()
	frame_ms.sort()
	var g: float = gpu_ms[int(gpu_ms.size() * 0.75)]
	var f: float = frame_ms[int(frame_ms.size() * 0.75)]
	# GPU timing can be missing on some drivers: fall back to the whole frame time.
	var t := g if g > 0.5 else f
	var pick := 0
	if t < 11.0:
		pick = 3
	elif t < 21.0:
		pick = 2
	elif t < 30.0:
		pick = 1
	pick = mini(pick, guess + 1)
	print("benchmark: gpu %.1f ms, frame %.1f ms -> %s" % [g, f, NAMES[pick]])
	return pick


# ------------------------------------------------------------------ heat guard

func _process(dt: float) -> void:
	if _bench_on or not auto_drop or level == 0:
		return
	var target := 1.0 / target_fps()
	if dt > target * 1.3:
		_slow += dt
	else:
		_slow = maxf(0.0, _slow - dt * 0.5)
	if _slow > 12.0:
		_slow = 0.0
		note = "Graphics lowered to %s to keep the flight smooth." % NAMES[level - 1]
		set_level(level - 1)
