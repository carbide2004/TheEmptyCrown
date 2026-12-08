class_name CampaignIntro2DView
extends Control
## 2D animated hand-painted campaign prologue cinematic ("序章 · 冬至颁历 / The Empty Crown").
## Drives 10 full-frame painterly plates (assets/cinematic_2d/*.jpg) with eased Ken Burns camera
## motion, organic breathing drift, damped impact shake, stage-locked 2D puppet & action effects
## (Intro2DActionLayer), shader-driven living effects (candle flicker, heat shimmer, upper-frame
## wind wave, split-tone grading, ink-brush & burn-flash transitions), depth-layered 2D
## atmospheric particles, widescreen letterbox typography, and multi-track crossfading audio
## with BGM auto-ducking behind narration.
## Controls: Space / Enter / left click = next shot; hold Esc = skip.

signal finished

const DATA_PATH: String = "res://data/campaign_intro_2d.json"
const PLATE_SHADER_PATH: String = "res://assets/shaders/intro_2d_plate.gdshader"
const CAMPAIGN_SCENE_PATH: String = "res://scenes/campaign.tscn"
const MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"
const FONT_BODY_PATH: String = "res://assets/fonts/NotoSerifSC-SemiBold.ttf"
const GRAIN_TEX_PATH: String = "res://assets/ui/ui_grain.png"
const CINE_AUDIO_DIR: String = "res://assets/audio/cinematic_2d/"
const AUDIO_DIR: String = "res://assets/audio/"

const BAR_RATIO: float = 0.115
const SKIP_HOLD_SECONDS: float = 0.9
const END_FADE: float = 1.1
const BGM_DB: float = -12.0
const BGM_DUCK_DB: float = -4.5
const AMB_DB: float = -14.0
const VO_DB: float = 0.5
const SILENT_DB: float = -80.0

## When false (headless tests) the view only emits `finished` instead of changing scene.
var change_scene_on_finish: bool = true

var campaign: CampaignWorld
var cuts: Array[Dictionary] = []

var _data: Dictionary = {}
var _is_replay: bool = false
var _registry: DataRegistry
var _cps: float = 8.5
var _line_gap: float = 0.55
var _image_dir: String = "res://assets/cinematic_2d/"
var _sprite_dir: String = "res://assets/cinematic_2d/sprites/"
var _audio_dir: String = CINE_AUDIO_DIR

var _cut_index: int = 0
var _cut_time: float = 0.0
var _clock: float = 0.0
var _skip_hold: float = 0.0
var _ending: bool = false
var _end_time: float = 0.0
var _done: bool = false
var _has_active_cut: bool = false

# Dual-plate stage & transition state
var _stage: Control
var _plate_prev: TextureRect
var _plate_curr: TextureRect
var _action_prev: Intro2DActionLayer
var _action_curr: Intro2DActionLayer
var _flash_rect: ColorRect
var _mat_prev: ShaderMaterial
var _mat_curr: ShaderMaterial
var _plate_shader: Shader
var _grain_tex: Texture2D
var _plate_textures: Dictionary = {} # image_filename -> Texture2D
var _sprite_textures: Dictionary = {} # sprite_filename -> Texture2D

var _curr_tex: Texture2D
var _curr_overscan: float = 1.10
var _prev_cut: Dictionary = {}
var _prev_cut_index: int = -1
var _prev_cut_time: float = 0.0
var _prev_tex: Texture2D
var _prev_overscan: float = 1.10
var _trans_active: bool = false
var _trans_type: String = "fade"
var _trans_dur: float = 1.0

# Atmospheric particle layer
var _particles: Intro2DParticles

# Cinema overlay UI
var _ui_root: Control
var _bar_top: ColorRect
var _bar_bottom: ColorRect
var _chapter_box: VBoxContainer
var _era_label: Label
var _era_rule: ColorRect
var _place_label: Label
var _sub_label: Label
var _sub_zh: Label
var _sub_en: Label
var _title_box: VBoxContainer
var _title_zh: Label
var _title_en: Label
var _title_rule_l: ColorRect
var _title_rule_r: ColorRect
var _skip_label: Label
var _skip_bar: ColorRect
var _fade_rect: ColorRect
var _font_bold: Font
var _font_body: Font

# Multi-track audio engine (2-ch BGM + 2-ch Ambience + 1 VO + 8 SFX pool)
var _bgm: Array[AudioStreamPlayer] = []
var _bgm_weight: Array[float] = [0.0, 0.0]
var _bgm_target: Array[float] = [0.0, 0.0]
var _bgm_active: int = 0
var _bgm_id: String = "#"
var _bgm_duck_db: float = 0.0

var _amb: Array[AudioStreamPlayer] = []
var _amb_weight: Array[float] = [0.0, 0.0]
var _amb_target: Array[float] = [0.0, 0.0]
var _amb_active: int = 0
var _amb_id: String = "#"

var _vo: AudioStreamPlayer
var _sfx: Array[AudioStreamPlayer] = []
var _sfx_fired: Dictionary = {}
var _vo_fired: Dictionary = {}
var _streams: Dictionary = {} # key -> AudioStream


## Custom _draw()-based depth-layered 2D atmospheric particle overlay.
## Runs cleanly across Forward+, Compatibility, and headless without GPU compile hitches.
class Intro2DParticles extends Control:
	const VALID_PRESETS: Array[String] = [
		"",
		"dust_warm",
		"dust_moon",
		"mist_grey",
		"snow_wind",
		"ash_drift",
		"embers_rise",
		"rain_slant",
		"morning_mist",
	]

	var _preset: String = ""
	var _particles: Array[Dictionary] = []
	var _time: float = 0.0
	var _fade_alpha: float = 0.0
	var _is_headless: bool = false
	var _seed_counter: int = 1

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_is_headless = (DisplayServer.get_name() == "headless")

	func get_preset() -> String:
		return _preset

	func set_preset(preset: String, immediate: bool = false) -> void:
		var clean: String = preset if VALID_PRESETS.has(preset) else ""
		if clean == _preset and not _particles.is_empty():
			if immediate:
				_fade_alpha = 1.0
			return
		_preset = clean
		_fade_alpha = 1.0 if immediate else 0.0
		_seed_particles()
		if not _is_headless:
			queue_redraw()

	func step(delta: float) -> void:
		var dt: float = clampf(delta, 0.0, 0.1)
		_time += dt
		if _preset.is_empty():
			_fade_alpha = maxf(0.0, _fade_alpha - dt * 2.4)
			if not _is_headless:
				queue_redraw()
			return
		_fade_alpha = minf(1.0, _fade_alpha + dt * 1.65)
		var gust: float = 0.85 + 0.25 * sin(_time * 0.82) + 0.12 * sin(_time * 1.93 + 1.1)
		for p: Dictionary in _particles:
			var depth: float = float(p["depth"])
			var ph: float = float(p["phase"])
			var vx: float = float(p["vx"])
			var vy: float = float(p["vy"])
			var x: float = float(p["x"])
			var y: float = float(p["y"])
			var kind: String = String(p["kind"])
			match kind:
				"dust_warm", "dust_moon", "dawn_mote":
					x += (vx + sin(_time * 0.85 + ph) * 0.0045) * depth * dt
					y += (vy + cos(_time * 0.65 + ph * 1.3) * 0.0035) * depth * dt
				"mist_puff", "dawn_mist":
					x += vx * (0.75 + 0.35 * gust) * depth * dt
					y += sin(_time * 0.32 + ph) * 0.0025 * dt
				"snow":
					x += vx * gust * depth * dt
					y += (vy + sin(_time * 1.6 + ph) * 0.012) * depth * dt
				"ash":
					x += (vx * gust + sin(_time * 1.35 + ph) * 0.014) * depth * dt
					y += (vy + cos(_time * 1.1 + ph * 0.9) * 0.007) * depth * dt
					p["rot"] = float(p["rot"]) + float(p["vrot"]) * dt
				"ember":
					x += (vx + sin(_time * 2.4 + ph) * 0.022) * depth * dt
					y += vy * (0.88 + 0.25 * sin(_time * 1.7 + ph)) * depth * dt
				"rain":
					x += vx * depth * dt
					y += vy * depth * dt
				_:
					x += vx * depth * dt
					y += vy * depth * dt
			# Seamless edge wrap
			var margin: float = 0.14 if (kind == "mist_puff" or kind == "dawn_mist") else 0.05
			if x > 1.0 + margin:
				x = -margin
			elif x < -margin:
				x = 1.0 + margin
			if y > 1.0 + margin:
				y = -margin
			elif y < -margin:
				y = 1.0 + margin
			p["x"] = x
			p["y"] = y
		if not _is_headless:
			queue_redraw()

	func _seed_particles() -> void:
		_particles.clear()
		if _preset.is_empty():
			return
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		_seed_counter += 1
		rng.seed = int(_preset.hash()) ^ (61200 + _seed_counter * 131)
		match _preset:
			"dust_warm":
				for _i: int in range(44):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "dust_warm",
						"x": rng.randf(),
						"y": rng.randf_range(0.08, 0.92),
						"vx": rng.randf_range(-0.006, 0.014),
						"vy": rng.randf_range(-0.015, -0.003),
						"depth": depth,
						"radius": rng.randf_range(1.2, 3.1) * depth,
						"alpha": rng.randf_range(0.14, 0.42) * (0.65 + 0.35 * depth),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})
			"dust_moon":
				for _i: int in range(40):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "dust_moon",
						"x": rng.randf(),
						"y": rng.randf_range(0.08, 0.92),
						"vx": rng.randf_range(-0.009, 0.009),
						"vy": rng.randf_range(0.003, 0.013),
						"depth": depth,
						"radius": rng.randf_range(1.1, 2.7) * depth,
						"alpha": rng.randf_range(0.12, 0.34) * (0.6 + 0.4 * depth),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})
			"mist_grey":
				for _i: int in range(18):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "mist_puff",
						"x": rng.randf_range(-0.1, 1.1),
						"y": rng.randf_range(0.32, 0.90),
						"vx": rng.randf_range(0.012, 0.030),
						"vy": 0.0,
						"depth": depth,
						"radius": rng.randf_range(95.0, 210.0) * (0.7 + 0.5 * depth),
						"alpha": rng.randf_range(0.024, 0.062),
						"phase": rng.randf_range(0.0, TAU),
						"rot": rng.randf_range(-0.12, 0.12),
						"vrot": 0.0,
					})
				for _i: int in range(22):
					var depth2: float = _pick_depth(rng)
					_particles.append({
						"kind": "dust_moon",
						"x": rng.randf(),
						"y": rng.randf_range(0.10, 0.90),
						"vx": rng.randf_range(0.010, 0.028),
						"vy": rng.randf_range(-0.004, 0.005),
						"depth": depth2,
						"radius": rng.randf_range(1.0, 2.2) * depth2,
						"alpha": rng.randf_range(0.10, 0.25),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})
			"snow_wind":
				for _i: int in range(66):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "snow",
						"x": rng.randf(),
						"y": rng.randf(),
						"vx": rng.randf_range(0.085, 0.185),
						"vy": rng.randf_range(0.045, 0.115),
						"depth": depth,
						"radius": rng.randf_range(1.3, 3.6) * depth,
						"alpha": rng.randf_range(0.18, 0.58) * (0.55 + 0.45 * depth),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})
			"ash_drift":
				for i: int in range(48):
					var depth: float = _pick_depth(rng)
					var glowing: bool = (i % 7 == 0)
					_particles.append({
						"kind": "ash",
						"x": rng.randf(),
						"y": rng.randf(),
						"vx": rng.randf_range(0.022, 0.064),
						"vy": rng.randf_range(-0.018, 0.022),
						"depth": depth,
						"radius": rng.randf_range(1.8, 4.2) * depth,
						"alpha": rng.randf_range(0.24, 0.56) if not glowing else rng.randf_range(0.35, 0.68),
						"phase": rng.randf_range(0.0, TAU),
						"rot": rng.randf_range(0.0, TAU),
						"vrot": rng.randf_range(-2.2, 2.2),
						"glow": glowing,
					})
			"embers_rise":
				for _i: int in range(52):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "ember",
						"x": rng.randf(),
						"y": rng.randf_range(0.08, 1.04),
						"vx": rng.randf_range(-0.016, 0.026),
						"vy": rng.randf_range(-0.105, -0.032),
						"depth": depth,
						"radius": rng.randf_range(1.2, 3.0) * depth,
						"alpha": rng.randf_range(0.32, 0.78) * (0.6 + 0.4 * depth),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})
			"rain_slant":
				for _i: int in range(78):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "rain",
						"x": rng.randf(),
						"y": rng.randf(),
						"vx": rng.randf_range(-0.18, -0.12),
						"vy": rng.randf_range(0.62, 0.96),
						"depth": depth,
						"radius": rng.randf_range(14.0, 32.0) * depth,
						"alpha": rng.randf_range(0.11, 0.30) * (0.55 + 0.45 * depth),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})
			"morning_mist":
				for _i: int in range(16):
					var depth: float = _pick_depth(rng)
					_particles.append({
						"kind": "dawn_mist",
						"x": rng.randf_range(-0.1, 1.1),
						"y": rng.randf_range(0.45, 0.90),
						"vx": rng.randf_range(0.010, 0.024),
						"vy": 0.0,
						"depth": depth,
						"radius": rng.randf_range(110.0, 240.0) * (0.7 + 0.5 * depth),
						"alpha": rng.randf_range(0.024, 0.058),
						"phase": rng.randf_range(0.0, TAU),
						"rot": rng.randf_range(-0.08, 0.08),
						"vrot": 0.0,
					})
				for _i: int in range(28):
					var depth2: float = _pick_depth(rng)
					_particles.append({
						"kind": "dawn_mote",
						"x": rng.randf(),
						"y": rng.randf_range(0.14, 0.92),
						"vx": rng.randf_range(0.004, 0.016),
						"vy": rng.randf_range(-0.014, -0.003),
						"depth": depth2,
						"radius": rng.randf_range(1.2, 2.8) * depth2,
						"alpha": rng.randf_range(0.14, 0.38),
						"phase": rng.randf_range(0.0, TAU),
						"rot": 0.0,
						"vrot": 0.0,
					})

	static func _pick_depth(rng: RandomNumberGenerator) -> float:
		var bucket: int = rng.randi_range(0, 2)
		if bucket == 0:
			return rng.randf_range(0.38, 0.58)
		if bucket == 1:
			return rng.randf_range(0.62, 0.84)
		return rng.randf_range(0.88, 1.15)

	func _draw() -> void:
		if _is_headless or _fade_alpha <= 0.005 or _particles.is_empty():
			return
		var sz: Vector2 = size
		if sz.x <= 1.0 or sz.y <= 1.0:
			return
		var scale_ref: float = sz.y / 1080.0
		var bar_h: float = sz.y * BAR_RATIO
		for p: Dictionary in _particles:
			var nx: float = float(p["x"])
			var ny: float = float(p["y"])
			var pos: Vector2 = Vector2(nx * sz.x, ny * sz.y)
			# Soft fade near letterbox borders so particles never pop harshly at bar edges
			var edge_y: float = clampf(minf((pos.y - bar_h + 24.0) / 64.0, (sz.y - bar_h - pos.y + 24.0) / 64.0), 0.0, 1.0)
			if edge_y <= 0.01:
				continue
			var ph: float = float(p["phase"])
			var kind: String = String(p["kind"])
			var r: float = float(p["radius"]) * scale_ref
			var a: float = float(p["alpha"]) * edge_y * _fade_alpha
			match kind:
				"dust_warm":
					var tw: float = 0.62 + 0.38 * sin(_time * 2.1 + ph)
					var af: float = a * tw
					draw_circle(pos, r * 2.4, Color(0.98, 0.78, 0.42, af * 0.22))
					draw_circle(pos, r * 0.9, Color(1.0, 0.92, 0.72, af * 0.90))
				"dust_moon":
					var tw2: float = 0.60 + 0.40 * sin(_time * 1.8 + ph)
					var af2: float = a * tw2
					draw_circle(pos, r * 2.2, Color(0.70, 0.82, 0.98, af2 * 0.22))
					draw_circle(pos, r * 0.85, Color(0.88, 0.93, 1.0, af2 * 0.85))
				"dawn_mote":
					var tw3: float = 0.65 + 0.35 * sin(_time * 2.3 + ph)
					var af3: float = a * tw3
					draw_circle(pos, r * 2.3, Color(1.0, 0.84, 0.58, af3 * 0.24))
					draw_circle(pos, r * 0.9, Color(1.0, 0.95, 0.82, af3 * 0.92))
				"mist_puff":
					var pulse: float = 0.82 + 0.18 * sin(_time * 0.65 + ph)
					var am: float = a * pulse
					_draw_soft_mist(pos, r * 1.85, r * 0.46, float(p["rot"]), Color(0.76, 0.80, 0.82, am))
				"dawn_mist":
					var pulse2: float = 0.82 + 0.18 * sin(_time * 0.55 + ph)
					var am2: float = a * pulse2
					_draw_soft_mist(pos, r * 2.05, r * 0.42, float(p["rot"]), Color(0.98, 0.84, 0.66, am2))
				"snow":
					var tws: float = 0.72 + 0.28 * sin(_time * 3.1 + ph)
					var asnow: float = a * tws
					var streak: Vector2 = Vector2(r * 1.6, r * 0.9)
					draw_line(pos - streak * 0.4, pos + streak * 0.4, Color(0.86, 0.92, 0.98, asnow * 0.35), maxf(1.0, r * 0.8), true)
					draw_circle(pos, r * 1.6, Color(0.84, 0.91, 0.98, asnow * 0.22))
					draw_circle(pos, r * 0.8, Color(0.95, 0.97, 1.0, asnow * 0.90))
				"ash":
					var glow: bool = bool(p.get("glow", false))
					var rot: float = float(p["rot"])
					var c_ash: Color = Color(0.95, 0.52, 0.18, a) if glow else Color(0.24, 0.22, 0.20, a * 0.85)
					if glow:
						draw_circle(pos, r * 2.2, Color(0.98, 0.44, 0.12, a * 0.28))
					var ca: float = cos(rot)
					var sa: float = sin(rot)
					var pts: PackedVector2Array = PackedVector2Array([
						pos + Vector2(-r * 1.1 * ca, -r * 1.1 * sa),
						pos + Vector2(-r * 0.55 * sa, r * 0.55 * ca),
						pos + Vector2(r * 1.0 * ca, r * 1.0 * sa),
						pos + Vector2(r * 0.45 * sa, -r * 0.45 * ca),
					])
					draw_colored_polygon(pts, c_ash)
				"ember":
					var twe: float = 0.68 + 0.32 * sin(_time * 5.2 + ph)
					var ae: float = a * twe
					var tail: Vector2 = Vector2(-float(p["vx"]) * 26.0, -float(p["vy"]) * 26.0) * scale_ref
					draw_line(pos, pos + tail, Color(0.98, 0.46, 0.12, ae * 0.32), maxf(1.0, r * 0.85), true)
					draw_circle(pos, r * 2.6, Color(0.98, 0.44, 0.10, ae * 0.24))
					draw_circle(pos, r * 0.95, Color(1.0, 0.84, 0.42, ae))
				"rain":
					var len_px: float = r
					var dir_v: Vector2 = Vector2(-0.24, 0.97) * len_px
					var lw: float = maxf(1.0, 1.15 * float(p["depth"]) * scale_ref)
					draw_line(pos, pos + dir_v, Color(0.76, 0.83, 0.90, a), lw, true)

	func _draw_soft_mist(pos: Vector2, rx: float, ry: float, rot: float, base_col: Color) -> void:
		draw_set_transform(pos, rot, Vector2(rx, ry))
		draw_circle(Vector2.ZERO, 1.0, Color(base_col.r, base_col.g, base_col.b, base_col.a * 0.45))
		draw_circle(Vector2.ZERO, 0.68, Color(base_col.r, base_col.g, base_col.b, base_col.a * 0.55))
		draw_circle(Vector2.ZERO, 0.36, Color(base_col.r, base_col.g, base_col.b, base_col.a * 0.45))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Stage-locked 2D puppet & sound-synced action animation layer.
## Mounted as a full-rect clipped child of each TextureRect plate so puppets and painted effects
## inherit Ken Burns zoom, pan, rotation, breathing drift, and impact shake in 1:1 pixel lockstep.
## 100% deterministic from `cut_time` so `seek(index, time)` lands on the exact animation frame.
class Intro2DActionLayer extends Control:
	const VALID_ANIM_TYPES: Array[String] = [
		"wax_stamp",
		"goblet_spill",
		"west_bolts",
		"north_volley_surf",
		"steppe_gallop",
		"brazier_burn",
		"moonlight_crown",
		"hand_coins_slam",
		"sword_plunge",
		"dawn_march",
	]

	var _anim: Dictionary = {}
	var _anim_type: String = ""
	var _sprite_tex: Texture2D = null
	var _cut_time: float = 0.0
	var _is_headless: bool = false
	var _fire_rect: TextureRect = null
	var _fire_mat: ShaderMaterial = null

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		position = Vector2.ZERO
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		_is_headless = (DisplayServer.get_name() == "headless")
		if not _is_headless:
			var fsh: Shader = load("res://assets/shaders/intro_2d_fire.gdshader") as Shader
			var ftex: Texture2D = ViewAssetUtils.load_texture("res://assets/cinematic_2d/sprites/06_fire_plume.png")
			if fsh != null and ftex != null:
				_fire_mat = ShaderMaterial.new()
				_fire_mat.shader = fsh
				_fire_rect = TextureRect.new()
				_fire_rect.texture = ftex
				_fire_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				_fire_rect.stretch_mode = TextureRect.STRETCH_SCALE
				_fire_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_fire_rect.material = _fire_mat
				_fire_rect.visible = false
				add_child(_fire_rect)

	func configure(anim: Dictionary, sprite_tex: Texture2D) -> void:
		_anim = anim
		var raw_type: String = String(anim.get("type", ""))
		_anim_type = raw_type if VALID_ANIM_TYPES.has(raw_type) else ""
		_sprite_tex = sprite_tex
		_cut_time = 0.0
		if _fire_rect != null:
			_fire_rect.visible = false
		if not _is_headless:
			queue_redraw()

	func set_state(cut_time: float) -> void:
		_cut_time = maxf(0.0, cut_time)
		_sync_fire_overlay()
		if not _is_headless:
			queue_redraw()

	func _sync_fire_overlay() -> void:
		if _fire_rect == null or _fire_mat == null:
			return
		if _anim_type != "brazier_burn":
			_fire_rect.visible = false
			return
		var ignite_at: float = float(_anim.get("ignite_at", 1.95))
		var dt_i: float = _cut_time - ignite_at
		if dt_i < 0.0 or size.x <= 1.0 or size.y <= 1.0:
			_fire_rect.visible = false
			return
		var brazier_norm: Vector2 = _v2(_anim.get("brazier_pos", [0.285, 0.625]), Vector2(0.285, 0.625))
		var fw: float = size.x * 0.34
		var fh: float = size.y * 0.64
		_fire_rect.position = Vector2(brazier_norm.x * size.x - fw * 0.44, brazier_norm.y * size.y - fh * 0.86)
		_fire_rect.size = Vector2(fw, fh)
		var env: float = smoothstep(0.0, 0.42, dt_i)
		var boost: float = 1.0 + 0.20 * sin(clampf(dt_i / 0.40, 0.0, 1.0) * PI) if dt_i < 0.40 else 1.0
		_fire_mat.set_shader_parameter("time_sec", _cut_time)
		_fire_mat.set_shader_parameter("intensity", env * boost)
		_fire_rect.visible = true

	func get_anim_type() -> String:
		return _anim_type

	func get_cut_time() -> float:
		return _cut_time

	func get_sprite_texture() -> Texture2D:
		return _sprite_tex

	func is_active() -> bool:
		return not _anim_type.is_empty()

	static func _v2(val: Variant, fallback: Vector2) -> Vector2:
		if val is Array:
			var arr: Array = val as Array
			if arr.size() >= 2:
				return Vector2(float(arr[0]), float(arr[1]))
		return fallback

	static func _hash_f(idx: int, salt: float) -> float:
		var s: float = sin(float(idx) * 127.1 + salt * 311.7) * 43758.5453123
		return s - floorf(s)

	func _draw_sprite_pivoted(tex: Texture2D, world_pos: Vector2, draw_size: Vector2, pivot_uv: Vector2, rot: float, tint: Color = Color.WHITE) -> void:
		if tex == null or draw_size.x <= 0.5 or draw_size.y <= 0.5:
			return
		draw_set_transform(world_pos, rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-pivot_uv * draw_size, draw_size), false, tint)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_soft_ellipse(pos: Vector2, rx: float, ry: float, rot: float, col: Color) -> void:
		if rx <= 0.5 or ry <= 0.5 or col.a <= 0.002:
			return
		draw_set_transform(pos, rot, Vector2(rx, ry))
		draw_circle(Vector2.ZERO, 1.0, Color(col.r, col.g, col.b, col.a * 0.24))
		draw_circle(Vector2.ZERO, 0.72, Color(col.r, col.g, col.b, col.a * 0.34))
		draw_circle(Vector2.ZERO, 0.45, Color(col.r, col.g, col.b, col.a * 0.42))
		draw_circle(Vector2.ZERO, 0.22, Color(col.r, col.g, col.b, col.a * 0.32))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_ellipse_ring(pos: Vector2, rx: float, ry: float, rot: float, width: float, col: Color) -> void:
		if rx <= 0.5 or ry <= 0.5 or col.a <= 0.002:
			return
		var segs: int = 36
		var pts: PackedVector2Array = PackedVector2Array()
		var cr: float = cos(rot)
		var sr: float = sin(rot)
		for i: int in range(segs + 1):
			var ang: float = (float(i) / float(segs)) * TAU
			var lx: float = cos(ang) * rx
			var ly: float = sin(ang) * ry
			pts.append(pos + Vector2(lx * cr - ly * sr, lx * sr + ly * cr))
		draw_polyline(pts, col, maxf(1.0, width), true)

	func _draw_candle_halo(pos: Vector2, radius_px: float, t: float, seed_idx: float, intensity: float = 1.0) -> void:
		var flick: float = 0.84 + 0.11 * sin(t * 7.8 + seed_idx * 2.3) + 0.07 * sin(t * 15.3 + seed_idx * 4.1) + 0.04 * cos(t * 24.7 + seed_idx)
		var sway_x: float = (sin(t * 6.4 + seed_idx * 1.9) * 0.045 + sin(t * 14.1 + seed_idx) * 0.02) * radius_px
		var sway_y: float = -absf(sin(t * 9.2 + seed_idx * 3.1)) * 0.03 * radius_px
		var p: Vector2 = pos + Vector2(sway_x, sway_y)
		var r: float = radius_px * (0.92 + 0.12 * flick)
		var a: float = clampf(intensity * flick, 0.2, 1.3)
		_draw_soft_ellipse(p, r * 2.1, r * 1.85, 0.0, Color(1.0, 0.54, 0.16, 0.28 * a))
		_draw_soft_ellipse(p, r * 1.15, r * 1.10, 0.0, Color(1.0, 0.76, 0.30, 0.38 * a))
		_draw_soft_ellipse(p + Vector2(0.0, -r * 0.08), r * 0.42, r * 0.62, sway_x * 0.03, Color(1.0, 0.89, 0.56, 0.58 * a))
		draw_circle(p + Vector2(0.0, -r * 0.04), r * 0.16, Color(1.0, 0.97, 0.86, 0.78 * a))

	func _draw_glint_star(pos: Vector2, radius_px: float, alpha: float, rot: float, col: Color) -> void:
		if alpha <= 0.01 or radius_px <= 1.0:
			return
		_draw_soft_ellipse(pos, radius_px * 0.58, radius_px * 0.58, 0.0, Color(col.r, col.g, col.b, alpha * 0.45))
		draw_set_transform(pos, rot, Vector2.ONE)
		var long_r: float = radius_px
		var short_r: float = radius_px * 0.11
		var cross_r: float = radius_px * 0.62
		var diag_r: float = radius_px * 0.32
		var c_main: Color = Color(col.r, col.g, col.b, alpha)
		var horiz: PackedVector2Array = PackedVector2Array([
			Vector2(-long_r, 0.0), Vector2(0.0, -short_r), Vector2(long_r, 0.0), Vector2(0.0, short_r),
		])
		var vert: PackedVector2Array = PackedVector2Array([
			Vector2(0.0, -cross_r), Vector2(short_r, 0.0), Vector2(0.0, cross_r), Vector2(-short_r, 0.0),
		])
		draw_colored_polygon(horiz, c_main)
		draw_colored_polygon(vert, c_main)
		var c_diag: Color = Color(col.r, col.g, col.b, alpha * 0.55)
		draw_line(Vector2(-diag_r, -diag_r), Vector2(diag_r, diag_r), c_diag, maxf(1.0, radius_px * 0.05), true)
		draw_line(Vector2(-diag_r, diag_r), Vector2(diag_r, -diag_r), c_diag, maxf(1.0, radius_px * 0.05), true)
		draw_circle(Vector2.ZERO, maxf(1.2, radius_px * 0.10), Color(1.0, 1.0, 1.0, minf(1.0, alpha * 1.15)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_smoke_column(
		origin: Vector2,
		sz: Vector2,
		t: float,
		seed_id: int,
		puff_count: int,
		rise_h: float,
		drift_x: float,
		base_col: Color,
		puff_radius: float,
		rate: float,
		start_time: float = -10.0
	) -> void:
		var elapsed: float = t - start_time
		if elapsed <= 0.0:
			return
		var cycle_dur: float = 1.0 / maxf(0.05, rate)
		for i: int in range(puff_count):
			var phase_off: float = float(i) / float(maxi(1, puff_count))
			var local_t: float = elapsed - phase_off * cycle_dur
			if start_time > 0.0 and local_t < 0.0:
				continue
			var age: float = fposmod(elapsed * rate + phase_off, 1.0)
			if start_time > 0.0 and elapsed < cycle_dur:
				age = clampf(local_t / cycle_dur, 0.0, 1.0)
			var h1: float = _hash_f(seed_id * 31 + i, 1.3)
			var h2: float = _hash_f(seed_id * 31 + i, 2.7)
			var curl_x: float = sin(age * 5.2 + h1 * TAU + t * 0.7) * puff_radius * (0.45 + age * 1.25)
			var px: float = origin.x + drift_x * sz.x * pow(age, 1.15) + curl_x
			var py: float = origin.y - rise_h * sz.y * age
			var fade_in: float = smoothstep(0.0, 0.14, age)
			var fade_out: float = 1.0 - smoothstep(0.45, 1.0, age)
			var r_mul: float = lerpf(0.55, 2.35, age) * (0.82 + 0.36 * h2)
			var a: float = base_col.a * fade_in * fade_out
			if a > 0.004:
				_draw_soft_ellipse(
					Vector2(px, py),
					puff_radius * r_mul * 1.18,
					puff_radius * r_mul * 0.86,
					(h1 - 0.5) * 0.8 + age * 0.4,
					Color(base_col.r, base_col.g, base_col.b, a)
				)

	func _draw() -> void:
		if _is_headless or _anim_type.is_empty():
			return
		var sz: Vector2 = size
		if sz.x <= 1.0 or sz.y <= 1.0:
			return
		match _anim_type:
			"wax_stamp":
				_draw_wax_stamp(sz, _cut_time)
			"goblet_spill":
				_draw_goblet_spill(sz, _cut_time)
			"west_bolts":
				_draw_west_bolts(sz, _cut_time)
			"north_volley_surf":
				_draw_north_volley_surf(sz, _cut_time)
			"steppe_gallop":
				_draw_steppe_gallop(sz, _cut_time)
			"brazier_burn":
				_draw_brazier_burn(sz, _cut_time)
			"moonlight_crown":
				_draw_moonlight_crown(sz, _cut_time)
			"hand_coins_slam":
				_draw_hand_coins_slam(sz, _cut_time)
			"sword_plunge":
				_draw_sword_plunge(sz, _cut_time)
			"dawn_march":
				_draw_dawn_march(sz, _cut_time)

	# 1. Shot 0: wax_stamp (01_stamp_arm.png)
	func _draw_wax_stamp(sz: Vector2, t: float) -> void:
		var press_start: float = float(_anim.get("press_start", 5.95))
		var impact_at: float = float(_anim.get("impact_at", 6.45))
		var lift_at: float = float(_anim.get("lift_at", 8.8))
		var wax_norm: Vector2 = _v2(_anim.get("wax_pos", [0.495, 0.590]), Vector2(0.495, 0.590))
		var wax_px: Vector2 = Vector2(wax_norm.x * sz.x, wax_norm.y * sz.y)
		var scale_ref: float = sz.y / 1080.0

		# Warm flickering candle flame halos
		var candles_var: Variant = _anim.get("candles", [])
		if candles_var is Array:
			var candles_arr: Array = candles_var as Array
			for i: int in range(candles_arr.size()):
				var c_norm: Vector2 = _v2(candles_arr[i], Vector2(0.2, 0.2))
				var c_px: Vector2 = Vector2(c_norm.x * sz.x, c_norm.y * sz.y)
				var base_r: float = sz.y * (0.044 if i < 2 else 0.036)
				_draw_candle_halo(c_px, base_r, t, float(i) + 1.0, 0.92)

		# Compute stamp offset, rotation & hover factor
		var off_norm: Vector2 = Vector2.ZERO
		var rot: float = 0.0
		var tremor_px: Vector2 = Vector2.ZERO
		var hover_frac: float = 1.0

		if t < press_start:
			var pre_p: float = smoothstep(press_start - 1.2, press_start, t)
			var base_off: Vector2 = Vector2(0.015, -0.155).lerp(Vector2(0.008, -0.110), pre_p)
			var breath_y: float = sin(t * 1.45) * 0.0042 * (1.0 - 0.55 * pre_p)
			var breath_x: float = cos(t * 1.05) * 0.0022 * (1.0 - 0.55 * pre_p)
			var fine_trem: float = sin(t * 15.5) * 0.00055
			off_norm = base_off + Vector2(breath_x + fine_trem, breath_y)
			rot = lerpf(-0.08, -0.045, pre_p) + sin(t * 1.3) * 0.012 * (1.0 - 0.5 * pre_p)
			hover_frac = clampf(-off_norm.y / 0.155, 0.0, 1.0)
		elif t < impact_at:
			var p: float = clampf((t - press_start) / maxf(0.01, impact_at - press_start), 0.0, 1.0)
			var slam: float = pow(p, 2.4)
			off_norm = Vector2(0.008, -0.110).lerp(Vector2(0.0, 0.002), slam)
			rot = lerpf(-0.045, 0.0, slam)
			hover_frac = clampf(maxf(0.0, -off_norm.y) / 0.155, 0.0, 1.0)
		elif t <= lift_at:
			var dt_hold: float = t - impact_at
			off_norm = Vector2(0.0, 0.002)
			var strain_env: float = 0.45 + 0.55 * exp(-dt_hold * 1.9)
			tremor_px = Vector2(sin(t * 39.0) * 0.85, cos(t * 47.0 + 0.7) * 1.2) * scale_ref * strain_env
			rot = sin(t * 31.0) * 0.003 * strain_env
			hover_frac = 0.0
		else:
			var lp: float = smoothstep(lift_at, lift_at + 1.35, t)
			off_norm = Vector2(0.012 * lp, lerpf(0.002, -0.075, lp))
			rot = -0.068 * lp
			hover_frac = clampf(lp * 0.55, 0.0, 1.0)

		# Freshly stamped glossy crimson seal imprint revealed at wax_pos once pressed
		if t >= impact_at:
			var dt_imp: float = t - impact_at
			var reveal: float = smoothstep(0.0, 0.12, dt_imp)
			var seal_rx: float = sz.x * 0.025
			var seal_ry: float = sz.y * 0.019
			_draw_soft_ellipse(wax_px, seal_rx * 1.55, seal_ry * 1.55, 0.0, Color(0.55, 0.08, 0.05, 0.36 * reveal))
			draw_set_transform(wax_px, -0.04, Vector2(seal_rx, seal_ry))
			draw_circle(Vector2.ZERO, 1.0, Color(0.46, 0.06, 0.07, 0.88 * reveal))
			draw_circle(Vector2.ZERO, 0.76, Color(0.68, 0.12, 0.10, 0.86 * reveal))
			draw_arc(Vector2.ZERO, 0.78, -PI * 0.85, -PI * 0.15, 20, Color(1.0, 0.78, 0.48, 0.65 * reveal), 0.14, true)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

			# Expanding warm molten crimson-gold wax ring & warm specular sheen right on impact
			if dt_imp < 0.85:
				var rp: float = clampf(dt_imp / 0.85, 0.0, 1.0)
				var ra: float = (1.0 - rp) * (1.0 - rp)
				var r_mul: float = lerpf(0.9, 3.1, pow(rp, 0.65))
				_draw_soft_ellipse(wax_px, seal_rx * r_mul * 1.1, seal_ry * r_mul * 1.1, 0.0, Color(0.95, 0.36, 0.14, 0.35 * ra))
				_draw_ellipse_ring(wax_px, seal_rx * r_mul, seal_ry * r_mul, 0.0, 3.2 * scale_ref, Color(1.0, 0.72, 0.34, 0.72 * ra))
			if dt_imp < 0.55:
				var sp: float = sin(clampf(dt_imp / 0.55, 0.0, 1.0) * PI)
				_draw_glint_star(wax_px + Vector2(-seal_rx * 0.3, -seal_ry * 0.25), 24.0 * scale_ref, 0.78 * sp, 0.2, Color(1.0, 0.86, 0.56))
			elif t > lift_at:
				# Glossy candlelit sheen glistening on freshly stamped wax after arm lifts
				var sheen_a: float = smoothstep(lift_at + 0.15, lift_at + 0.75, t) * (0.55 + 0.30 * sin(t * 5.2))
				_draw_glint_star(wax_px + Vector2(-seal_rx * 0.25, -seal_ry * 0.2), 18.0 * scale_ref, sheen_a * 0.68, 0.15, Color(1.0, 0.88, 0.62))

		# Elliptical contact shadow tightening & darkening as stamp nears parchment
		var sh_rx: float = lerpf(0.032, 0.068, hover_frac) * sz.x
		var sh_ry: float = lerpf(0.015, 0.030, hover_frac) * sz.y
		var sh_a: float = lerpf(0.56, 0.15, hover_frac)
		_draw_soft_ellipse(wax_px + Vector2(hover_frac * 0.012 * sz.x, 0.004 * sz.y), sh_rx, sh_ry, 0.0, Color(0.04, 0.02, 0.01, sh_a))

		# Stamp arm puppet (01_stamp_arm.png, height 0.62 * sz.y, pivot (0.36, 0.94))
		if _sprite_tex != null:
			var aspect: float = float(_sprite_tex.get_width()) / maxf(1.0, float(_sprite_tex.get_height()))
			var dh: float = 0.62 * sz.y
			var dw: float = dh * aspect
			var arm_pos: Vector2 = wax_px + Vector2(off_norm.x * sz.x, off_norm.y * sz.y) + tremor_px
			_draw_sprite_pivoted(_sprite_tex, arm_pos, Vector2(dw, dh), Vector2(0.36, 0.94), rot, Color(1.0, 0.98, 0.94, 1.0))

	# 2. Shot 1: goblet_spill (02_goblet.png)
	func _draw_goblet_spill(sz: Vector2, t: float) -> void:
		var impact_at: float = float(_anim.get("impact_at", 0.42))
		var land_norm: Vector2 = _v2(_anim.get("land_pos", [0.45, 0.835]), Vector2(0.45, 0.835))
		var rest_norm: Vector2 = _v2(_anim.get("rest_pos", [0.525, 0.855]), Vector2(0.525, 0.855))
		var wine_norm: Vector2 = _v2(_anim.get("wine_origin", [0.585, 0.875]), Vector2(0.585, 0.875))
		var scale_ref: float = sz.y / 1080.0

		# Faint shimmering cold moonlight diagonal rays from upper-right
		var ray_pulse: float = 0.78 + 0.22 * sin(t * 0.72)
		for ri: int in range(3):
			var r_off: float = float(ri) * 0.095
			var top_l: Vector2 = Vector2((0.76 + r_off) * sz.x, 0.0)
			var top_r: Vector2 = Vector2((0.84 + r_off) * sz.x, 0.0)
			var bot_r: Vector2 = Vector2((0.50 + r_off * 1.15) * sz.x, sz.y * 0.94)
			var bot_l: Vector2 = Vector2((0.36 + r_off * 1.15) * sz.x, sz.y * 0.94)
			var ra: float = (0.042 if ri == 1 else 0.028) * ray_pulse * (0.85 + 0.15 * sin(t * 1.1 + float(ri) * 1.7))
			draw_colored_polygon(
				PackedVector2Array([top_l, top_r, bot_r, bot_l]),
				Color(0.68, 0.80, 0.98, ra)
			)

		# Rising curling pale-gray candle smoke wisps from abandoned banquet table
		var smoke_var: Variant = _anim.get("smoke_points", [])
		if smoke_var is Array:
			var smoke_arr: Array = smoke_var as Array
			for si: int in range(smoke_arr.size()):
				var sp_norm: Vector2 = _v2(smoke_arr[si], Vector2(0.6, 0.48))
				var sp_px: Vector2 = Vector2(sp_norm.x * sz.x, sp_norm.y * sz.y)
				_draw_smoke_column(
					sp_px, sz, t, 10 + si, 9, 0.24, -0.025,
					Color(0.76, 0.80, 0.86, 0.22), 14.0 * scale_ref, 0.24
				)

		# Spreading dark-crimson glossy wine pool UNDERNEATH goblet starting at impact_at + 0.08s
		var wine_start: float = impact_at + 0.08
		if t > wine_start:
			var wp: float = clampf((t - wine_start) / 5.5, 0.0, 1.0)
			var we: float = 1.0 - pow(1.0 - wp, 2.1)
			var wine_px: Vector2 = Vector2(wine_norm.x * sz.x, wine_norm.y * sz.y)
			var pool_rx: float = sz.x * (0.022 + 0.155 * we)
			var pool_ry: float = sz.y * (0.008 + 0.046 * we)
			var center_shift: Vector2 = Vector2(pool_rx * 0.32, pool_ry * 0.14)
			var pool_center: Vector2 = wine_px + center_shift

			var segs: int = 28
			var outer_pts: PackedVector2Array = PackedVector2Array()
			var inner_pts: PackedVector2Array = PackedVector2Array()
			for i: int in range(segs):
				var ang: float = (float(i) / float(segs)) * TAU
				var lobe: float = 1.0 + 0.18 * sin(ang * 3.0 + 0.7) + 0.11 * cos(ang * 5.0 - 1.2) + 0.06 * sin(ang * 7.0 + 2.1)
				# Extra creeping tendril toward right-foreground
				var tendril: float = 1.0 + 0.20 * maxf(0.0, cos(ang - 0.25)) * we
				var rx_i: float = pool_rx * lobe * tendril
				var ry_i: float = pool_ry * lobe
				outer_pts.append(pool_center + Vector2(cos(ang) * rx_i, sin(ang) * ry_i))
				inner_pts.append(pool_center + Vector2(cos(ang) * rx_i * 0.64, sin(ang) * ry_i * 0.62))

			var pool_a: float = clampf(smoothstep(0.0, 0.12, wp) * 0.88, 0.0, 0.88)
			draw_colored_polygon(outer_pts, Color(0.243, 0.031, 0.055, pool_a)) # #3E080E
			draw_colored_polygon(inner_pts, Color(0.14, 0.015, 0.032, pool_a * 0.90))

			# Glossy cold-moonlight rim highlight & surface sheen
			var rim_pts: PackedVector2Array = PackedVector2Array()
			for i: int in range(12):
				var ang2: float = lerpf(-PI * 0.72, PI * 0.18, float(i) / 11.0)
				var lobe2: float = 1.0 + 0.18 * sin(ang2 * 3.0 + 0.7) + 0.11 * cos(ang2 * 5.0 - 1.2) + 0.06 * sin(ang2 * 7.0 + 2.1)
				var tendril2: float = 1.0 + 0.20 * maxf(0.0, cos(ang2 - 0.25)) * we
				rim_pts.append(pool_center + Vector2(cos(ang2) * pool_rx * lobe2 * tendril2 * 0.94, sin(ang2) * pool_ry * lobe2 * 0.94))
			draw_polyline(rim_pts, Color(0.76, 0.85, 0.98, 0.34 * smoothstep(0.0, 0.22, wp)), maxf(1.5, 2.4 * scale_ref), true)
			_draw_soft_ellipse(
				pool_center + Vector2(pool_rx * 0.18, -pool_ry * 0.18),
				pool_rx * 0.34, pool_ry * 0.24, -0.06,
				Color(0.72, 0.82, 0.96, 0.22 * smoothstep(0.08, 0.45, wp))
			)

		# Goblet puppet (02_goblet.png, width 0.22 * sz.x, center pivot)
		var gob_norm: Vector2 = rest_norm
		var gob_rot: float = 0.06
		var air_h: float = 0.0
		if t < impact_at:
			var p: float = clampf(t / maxf(0.01, impact_at), 0.0, 1.0)
			var gx: float = lerpf(0.26, land_norm.x, p)
			var gy: float = lerpf(0.62, land_norm.y, p * p)
			gob_norm = Vector2(gx, gy)
			gob_rot = lerpf(-0.85, -0.15, p)
			air_h = maxf(0.0, land_norm.y - gy)
		elif t < impact_at + 0.35:
			var bp: float = (t - impact_at) / 0.35
			var mid_x: float = lerpf(land_norm.x, rest_norm.x, 0.58)
			var mid_y: float = lerpf(land_norm.y, rest_norm.y, 0.58)
			var arc_y: float = 0.045 * sin(bp * PI)
			gob_norm = Vector2(lerpf(land_norm.x, mid_x, bp), lerpf(land_norm.y, mid_y, bp) - arc_y)
			gob_rot = lerpf(-0.15, 0.02, bp)
			air_h = arc_y
		else:
			var rp: float = clampf((t - (impact_at + 0.35)) / 1.15, 0.0, 1.0)
			var re: float = 1.0 - pow(1.0 - rp, 2.6)
			var mid_x2: float = lerpf(land_norm.x, rest_norm.x, 0.58)
			var mid_y2: float = lerpf(land_norm.y, rest_norm.y, 0.58)
			var micro_hop: float = 0.008 * sin((rp / 0.22) * PI) if rp < 0.22 else 0.0
			gob_norm = Vector2(lerpf(mid_x2, rest_norm.x, re), lerpf(mid_y2, rest_norm.y, re) - micro_hop)
			var settle_rock: float = sin(rp * PI * 3.0) * (1.0 - rp) * 0.032
			gob_rot = lerpf(0.02, 0.06, re) + settle_rock
			air_h = micro_hop

		var gob_px: Vector2 = Vector2(gob_norm.x * sz.x, gob_norm.y * sz.y)
		var ground_y_px: float = (gob_norm.y + air_h + 0.036) * sz.y
		var air_f: float = clampf(air_h / 0.14, 0.0, 1.0)
		_draw_soft_ellipse(
			Vector2(gob_px.x + 0.006 * sz.x, ground_y_px),
			lerpf(0.095, 0.055, air_f) * sz.x,
			lerpf(0.022, 0.012, air_f) * sz.y,
			0.04,
			Color(0.02, 0.02, 0.04, lerpf(0.58, 0.18, air_f))
		)

		if _sprite_tex != null:
			var inv_aspect: float = float(_sprite_tex.get_height()) / maxf(1.0, float(_sprite_tex.get_width()))
			var dw: float = 0.185 * sz.x
			var dh: float = dw * inv_aspect
			_draw_sprite_pivoted(_sprite_tex, gob_px, Vector2(dw, dh), Vector2(0.5, 0.5), gob_rot, Color(0.92, 0.96, 1.0, 1.0))

	# 3. Shot 2: west_bolts
	func _draw_west_bolts(sz: Vector2, t: float) -> void:
		var glint_at: float = float(_anim.get("glint_at", 0.6))
		var volley_at: float = float(_anim.get("volley_at", 3.4))
		var scale_ref: float = sz.y / 1080.0

		# Sweeping bright metallic steel glint flares on left knights' lances & right pikemen's spears
		var tips: Array[Vector2] = [
			Vector2(0.25, 0.53), Vector2(0.30, 0.51), Vector2(0.35, 0.55), Vector2(0.40, 0.52), Vector2(0.43, 0.54),
			Vector2(0.52, 0.44), Vector2(0.57, 0.40), Vector2(0.62, 0.48), Vector2(0.67, 0.42), Vector2(0.71, 0.52),
		]
		for i: int in range(tips.size()):
			var tip_px: Vector2 = Vector2(tips[i].x * sz.x, tips[i].y * sz.y)
			var primary_t: float = glint_at + float(i) * 0.17
			var dt1: float = t - primary_t
			var glint_a: float = 0.0
			if dt1 >= 0.0 and dt1 < 0.48:
				glint_a = maxf(glint_a, sin((dt1 / 0.48) * PI))
			# Periodic secondary glints across the steel forest
			var cycle_t: float = fposmod(t - glint_at - float(i) * 0.37, 2.8)
			if t > glint_at + 1.2 and cycle_t < 0.38:
				glint_a = maxf(glint_a, sin((cycle_t / 0.38) * PI) * 0.68)
			if glint_a > 0.02:
				var rad: float = (18.0 + 14.0 * glint_a) * scale_ref
				_draw_glint_star(tip_px, rad, glint_a * 0.92, 0.25 + float(i) * 0.15, Color(0.92, 0.96, 1.0))

		# 3 staggered waves (9 heavy iron crossbow bolts) zipping right-to-left
		var origins: Array[Vector2] = [
			Vector2(0.84, 0.35),
			Vector2(0.90, 0.56),
			Vector2(0.79, 0.24),
		]
		var wave_delays: Array[float] = [0.0, 0.38, 0.78]
		for w: int in range(3):
			for b: int in range(3):
				var idx: int = w * 3 + b
				var launch_t: float = volley_at + wave_delays[w] + float(b) * 0.055
				var dt_b: float = t - launch_t
				if dt_b < 0.0:
					continue
				var orig_n: Vector2 = origins[b] + Vector2((_hash_f(idx, 1.1) - 0.5) * 0.02, (_hash_f(idx, 2.2) - 0.5) * 0.03)
				var orig_px: Vector2 = Vector2(orig_n.x * sz.x, orig_n.y * sz.y)

				# Brief bowstring snap glint at origin
				if dt_b < 0.12:
					var snap_a: float = 1.0 - (dt_b / 0.12)
					_draw_glint_star(orig_px, 18.0 * scale_ref * snap_a, snap_a * 0.85, 0.0, Color(0.96, 0.94, 0.86))

				var flight_dur: float = 0.42 + _hash_f(idx, 3.3) * 0.12
				if dt_b > flight_dur + 0.10:
					continue
				var u: float = clampf(dt_b / flight_dur, 0.0, 1.15)
				var target_n: Vector2 = Vector2(-0.08, orig_n.y + lerpf(0.05, 0.15, _hash_f(idx, 4.4)))
				var pos_n: Vector2 = orig_n.lerp(target_n, u)
				pos_n.y += 0.032 * u * u - 0.018 * u # slight ballistic arc
				var pos_px: Vector2 = Vector2(pos_n.x * sz.x, pos_n.y * sz.y)

				var prev_u: float = maxf(0.0, u - 0.14)
				var prev_n: Vector2 = orig_n.lerp(target_n, prev_u)
				prev_n.y += 0.032 * prev_u * prev_u - 0.018 * prev_u
				var prev_px: Vector2 = Vector2(prev_n.x * sz.x, prev_n.y * sz.y)

				var dir_v: Vector2 = (pos_px - prev_px).normalized()
				if dir_v.length_squared() < 0.01:
					dir_v = Vector2(-1.0, 0.1).normalized()

				# Tapered white-grey air-wake trail
				var wake_segs: int = 5
				for ks: int in range(wake_segs):
					var f0: float = float(ks) / float(wake_segs)
					var f1: float = float(ks + 1) / float(wake_segs)
					var p0: Vector2 = prev_px.lerp(pos_px, f0)
					var p1: Vector2 = prev_px.lerp(pos_px, f1)
					draw_line(p0, p1, Color(0.86, 0.90, 0.94, 0.36 * f1), maxf(1.0, (1.2 + 1.8 * f1) * scale_ref), true)

				# Dark iron bolt shaft + steel tip glint
				var shaft_len: float = 34.0 * scale_ref
				var tail_px: Vector2 = pos_px - dir_v * shaft_len
				draw_line(tail_px, pos_px, Color(0.11, 0.12, 0.14, 0.96), maxf(2.0, 2.8 * scale_ref), true)
				draw_line(pos_px - dir_v * (shaft_len * 0.22), pos_px + dir_v * (4.0 * scale_ref), Color(0.84, 0.90, 0.96, 0.92), maxf(1.5, 2.2 * scale_ref), true)
				# Small dark tail flights
				var perp: Vector2 = Vector2(-dir_v.y, dir_v.x)
				draw_line(tail_px, tail_px - dir_v * (5.0 * scale_ref) + perp * (4.0 * scale_ref), Color(0.24, 0.22, 0.20, 0.85), maxf(1.0, 1.4 * scale_ref), true)
				draw_line(tail_px, tail_px - dir_v * (5.0 * scale_ref) - perp * (4.0 * scale_ref), Color(0.24, 0.22, 0.20, 0.85), maxf(1.0, 1.4 * scale_ref), true)

	# 4. Shot 3: north_volley_surf
	func _draw_north_volley_surf(sz: Vector2, t: float) -> void:
		var volley_at: float = float(_anim.get("volley_at", 1.4))
		var surf_at: float = float(_anim.get("surf_at", 4.2))
		var scale_ref: float = sz.y / 1080.0

		# Primary wave: 14 dark feathered yew longbow arrows arcing upward-right
		_draw_arrow_wave(sz, t, volley_at, 14, 1.0, 100, scale_ref)
		# Subtle second distant wave at volley_at + 2.8s
		_draw_arrow_wave(sz, t, volley_at + 2.8, 10, 0.65, 200, scale_ref)

		# Dramatic icy northern sea-spray & white foam plume along shoreline (0.70..0.95, 0.74..0.88)
		var dt_s: float = t - surf_at
		if dt_s >= 0.0:
			var foam_in: float = smoothstep(0.0, 0.35, dt_s)
			var surge_wave: float = 0.75 + 0.25 * sin(dt_s * 3.1)
			# Frothy shoreline surf wash
			for fi: int in range(8):
				var fx: float = lerpf(0.69, 0.96, float(fi) / 7.0)
				var fy: float = lerpf(0.84, 0.79, float(fi) / 7.0) + sin(dt_s * 2.6 + float(fi) * 1.1) * 0.008
				var frx: float = (0.045 + 0.022 * _hash_f(fi, 5.1)) * sz.x * foam_in
				var fry: float = (0.015 + 0.008 * _hash_f(fi, 6.2)) * sz.y * foam_in
				_draw_soft_ellipse(
					Vector2(fx * sz.x, fy * sz.y), frx, fry, -0.14,
					Color(0.86, 0.93, 0.98, 0.34 * foam_in * surge_wave)
				)

			# Ballistic icy spray burst & cascading foam plumes
			for pi: int in range(32):
				var delay: float = _hash_f(pi, 7.1) * 0.38
				var life: float = 1.15 + _hash_f(pi, 8.3) * 0.85
				var age_s: float = dt_s - delay
				if age_s < 0.0:
					continue
				# Primary big burst, then subtle lingering secondary shoreline splashes
				var is_primary: bool = (age_s <= life)
				var u_s: float = age_s / life if is_primary else fposmod(age_s, life * 1.35) / (life * 1.35)
				var power: float = 1.0 if is_primary else 0.42
				var ox: float = lerpf(0.71, 0.94, _hash_f(pi, 9.4))
				var oy: float = lerpf(0.85, 0.77, (ox - 0.71) / 0.23) + (_hash_f(pi, 10.5) - 0.5) * 0.03
				var vx: float = lerpf(-0.075, 0.035, _hash_f(pi, 11.6)) * power
				var vy: float = -lerpf(0.14, 0.30, _hash_f(pi, 12.7)) * power
				var grav: float = 0.44 * power
				var px: float = (ox + vx * u_s) * sz.x
				var py: float = (oy + vy * u_s + 0.5 * grav * u_s * u_s) * sz.y
				var env_a: float = smoothstep(0.0, 0.12, u_s) * (1.0 - smoothstep(0.55, 1.0, u_s)) * power
				if env_a <= 0.01:
					continue
				if pi % 3 == 0:
					var mr: float = (18.0 + 26.0 * u_s) * scale_ref * power
					_draw_soft_ellipse(Vector2(px, py), mr * 1.25, mr * 0.9, 0.0, Color(0.84, 0.92, 0.98, 0.36 * env_a))
				else:
					var dr: float = (2.4 + 3.2 * _hash_f(pi, 13.8)) * scale_ref
					draw_circle(Vector2(px, py), dr * 1.8, Color(0.80, 0.90, 0.98, 0.26 * env_a))
					draw_circle(Vector2(px, py), dr * 0.85, Color(0.95, 0.98, 1.0, 0.84 * env_a))

	func _draw_arrow_wave(sz: Vector2, t: float, start_t: float, count: int, alpha_mul: float, seed_base: int, scale_ref: float) -> void:
		for i: int in range(count):
			var launch_t: float = start_t + _hash_f(seed_base + i, 1.4) * 0.38
			var dt_a: float = t - launch_t
			if dt_a < 0.0 or dt_a > 1.75:
				continue
			var from_group_b: bool = (i % 2 == 1)
			var base_orig: Vector2 = Vector2(0.42, 0.44) if from_group_b else Vector2(0.32, 0.34)
			var orig_n: Vector2 = base_orig + Vector2((_hash_f(seed_base + i, 2.5) - 0.5) * 0.07, (_hash_f(seed_base + i, 3.6) - 0.5) * 0.05)
			var vx: float = lerpf(0.36, 0.52, _hash_f(seed_base + i, 4.7))
			var vy: float = -lerpf(0.34, 0.50, _hash_f(seed_base + i, 5.8))
			var grav: float = 0.42
			var pos_n: Vector2 = Vector2(orig_n.x + vx * dt_a, orig_n.y + vy * dt_a + 0.5 * grav * dt_a * dt_a)
			if pos_n.x > 1.08 or pos_n.y < -0.10 or pos_n.y > 1.05:
				continue
			var pos_px: Vector2 = Vector2(pos_n.x * sz.x, pos_n.y * sz.y)
			var vel_px: Vector2 = Vector2(vx * sz.x, (vy + grav * dt_a) * sz.y)
			var dir_v: Vector2 = vel_px.normalized()
			var perp: Vector2 = Vector2(-dir_v.y, dir_v.x)
			var env: float = smoothstep(0.0, 0.08, dt_a) * (1.0 - smoothstep(1.25, 1.75, dt_a)) * alpha_mul
			var arrow_len: float = (26.0 if alpha_mul > 0.8 else 19.0) * scale_ref
			var tail_px: Vector2 = pos_px - dir_v * arrow_len

			# Snowy motion streak
			draw_line(tail_px - dir_v * (arrow_len * 0.9), tail_px, Color(0.84, 0.91, 0.98, 0.24 * env), maxf(1.0, 1.4 * scale_ref), true)
			# Dark yew wood shaft
			draw_line(tail_px, pos_px, Color(0.11, 0.09, 0.07, 0.92 * env), maxf(1.4, 2.0 * scale_ref), true)
			# Iron arrowhead
			draw_line(pos_px - dir_v * (4.0 * scale_ref), pos_px + dir_v * (3.0 * scale_ref), Color(0.75, 0.82, 0.90, 0.88 * env), maxf(1.4, 2.2 * scale_ref), true)
			# Pale goose-feather fletching
			draw_line(tail_px + dir_v * (3.0 * scale_ref), tail_px - dir_v * (4.0 * scale_ref) + perp * (3.8 * scale_ref), Color(0.86, 0.88, 0.90, 0.78 * env), maxf(1.0, 1.3 * scale_ref), true)
			draw_line(tail_px + dir_v * (3.0 * scale_ref), tail_px - dir_v * (4.0 * scale_ref) - perp * (3.8 * scale_ref), Color(0.86, 0.88, 0.90, 0.78 * env), maxf(1.0, 1.3 * scale_ref), true)

	# 5. Shot 4: steppe_gallop
	func _draw_steppe_gallop(sz: Vector2, t: float) -> void:
		var gallop_start: float = float(_anim.get("gallop_start", 0.3))
		var scale_ref: float = sz.y / 1080.0

		# Thick dark rising smoke columns & flickering warm fire glow at charred ruin points
		var smoke_var: Variant = _anim.get("smoke_points", [])
		if smoke_var is Array:
			var smoke_arr: Array = smoke_var as Array
			for si: int in range(smoke_arr.size()):
				var sp_norm: Vector2 = _v2(smoke_arr[si], Vector2(0.5, 0.5))
				var sp_px: Vector2 = Vector2(sp_norm.x * sz.x, sp_norm.y * sz.y)
				var flick: float = 0.78 + 0.16 * sin(t * 9.3 + float(si) * 2.1) + 0.08 * cos(t * 17.7 + float(si))
				_draw_soft_ellipse(sp_px, 46.0 * scale_ref * flick, 26.0 * scale_ref * flick, 0.0, Color(0.98, 0.42, 0.10, 0.36 * flick))
				_draw_soft_ellipse(sp_px + Vector2(0.0, -4.0 * scale_ref), 22.0 * scale_ref * flick, 14.0 * scale_ref * flick, 0.0, Color(1.0, 0.72, 0.24, 0.44 * flick))
				_draw_smoke_column(
					sp_px, sz, t, 30 + si, 14, 0.36, 0.085,
					Color(0.13, 0.11, 0.10, 0.44), 26.0 * scale_ref, 0.26
				)

		# Fast billowing warm ochre dust clouds rolling right-to-left across foreground (y = 0.78..0.96)
		var g_env: float = smoothstep(gallop_start, gallop_start + 0.45, t)
		if g_env > 0.01:
			var t_run: float = maxf(0.0, t - gallop_start)
			for di: int in range(22):
				var speed: float = lerpf(0.18, 0.34, _hash_f(di, 1.7))
				var x0: float = _hash_f(di, 2.9)
				var x_norm: float = 1.16 - fposmod(x0 + t_run * speed, 1.32)
				var y_base: float = lerpf(0.79, 0.96, _hash_f(di, 3.8))
				var y_billow: float = sin(t_run * 3.8 + float(di) * 1.4) * 0.012
				var pos: Vector2 = Vector2(x_norm * sz.x, (y_base + y_billow) * sz.y)
				var rx: float = lerpf(62.0, 148.0, _hash_f(di, 4.9)) * scale_ref
				var ry: float = rx * lerpf(0.32, 0.48, _hash_f(di, 5.4))
				var edge_fade: float = smoothstep(-0.14, 0.06, x_norm) * (1.0 - smoothstep(0.94, 1.14, x_norm))
				var is_warm: bool = (di % 2 == 0)
				var c_dust: Color = Color(0.76, 0.56, 0.36, 0.28 * g_env * edge_fade) if is_warm else Color(0.58, 0.41, 0.26, 0.30 * g_env * edge_fade)
				_draw_soft_ellipse(pos, rx, ry, -0.06 + (_hash_f(di, 6.1) - 0.5) * 0.15, c_dust)
			# Kicked-up hoof grit specks streaming left
			for gi: int in range(18):
				var g_spd: float = lerpf(0.35, 0.62, _hash_f(gi, 7.2))
				var gx: float = 1.05 - fposmod(_hash_f(gi, 8.3) + t_run * g_spd, 1.12)
				var gy: float = lerpf(0.81, 0.95, _hash_f(gi, 9.4)) - absf(sin(t_run * 7.5 + float(gi))) * 0.022
				draw_circle(Vector2(gx * sz.x, gy * sz.y), (1.8 + 1.8 * _hash_f(gi, 10.5)) * scale_ref, Color(0.42, 0.28, 0.16, 0.55 * g_env))

	# 6. Shot 5: brazier_burn (06_scroll.png)
	func _draw_brazier_burn(sz: Vector2, t: float) -> void:
		var drop_start: float = float(_anim.get("drop_start", 1.45))
		var ignite_at: float = float(_anim.get("ignite_at", 1.95))
		var brazier_norm: Vector2 = _v2(_anim.get("brazier_pos", [0.285, 0.625]), Vector2(0.285, 0.625))
		var brazier_px: Vector2 = Vector2(brazier_norm.x * sz.x, brazier_norm.y * sz.y)
		var scale_ref: float = sz.y / 1080.0

		# Base warm pulsing coal-bed radiance over brazier
		var coal_flick: float = 0.85 + 0.15 * sin(t * 7.4) + 0.08 * cos(t * 14.9)
		_draw_soft_ellipse(brazier_px + Vector2(0.0, 12.0 * scale_ref), 145.0 * scale_ref, 56.0 * scale_ref, 0.0, Color(0.98, 0.38, 0.08, 0.28 * coal_flick))

		# Scroll puppet (06_scroll.png, width 0.255 * sz.x, center pivot)
		if t >= drop_start and _sprite_tex != null:
			var inv_aspect: float = float(_sprite_tex.get_height()) / maxf(1.0, float(_sprite_tex.get_width()))
			var dw: float = 0.255 * sz.x
			var dh: float = dw * inv_aspect
			var sc_norm: Vector2 = brazier_norm
			var sc_rot: float = -0.05
			var sc_tint: Color = Color(1.0, 0.94, 0.86, 1.0)

			if t < ignite_at:
				var p: float = clampf((t - drop_start) / maxf(0.01, ignite_at - drop_start), 0.0, 1.0)
				var fall: float = p * p
				sc_norm = Vector2(lerpf(brazier_norm.x + 0.045, brazier_norm.x, p), lerpf(0.12, brazier_norm.y, fall))
				sc_rot = lerpf(-0.28, -0.05, p)
			else:
				var dt_i: float = t - ignite_at
				var bounce_y: float = 0.0
				var bounce_r: float = 0.0
				if dt_i < 0.26:
					var bp: float = dt_i / 0.26
					bounce_y = -0.016 * sin(bp * PI) * (1.0 - bp)
					bounce_r = 0.045 * sin(bp * PI * 1.5) * (1.0 - bp)
				sc_norm = brazier_norm + Vector2(0.0, bounce_y)
				sc_rot = -0.05 + bounce_r
				var char_p: float = clampf(dt_i / 5.0, 0.0, 1.0)
				sc_tint = Color(1.0, 0.85, 0.70, 1.0).lerp(Color(0.42, 0.28, 0.22, 1.0), char_p)

			var sc_px: Vector2 = Vector2(sc_norm.x * sz.x, sc_norm.y * sz.y)
			_draw_sprite_pivoted(_sprite_tex, sc_px, Vector2(dw, dh), Vector2(0.5, 0.5), sc_rot, sc_tint)

		# Ignition burst, glowing ember halo & rising sparks (painterly turbulent flames+smoke rendered via _fire_rect shader!)
		if t >= ignite_at:
			var dt_i: float = t - ignite_at
			var fire_env: float = smoothstep(0.0, 0.24, dt_i)
			var fire_flick: float = 0.86 + 0.14 * sin(t * 11.2) + 0.09 * sin(t * 19.7 + 1.3)
			_draw_soft_ellipse(
				brazier_px + Vector2(0.0, -24.0 * scale_ref),
				220.0 * scale_ref * fire_flick, 160.0 * scale_ref * fire_flick, 0.0,
				Color(1.0, 0.44, 0.08, 0.30 * fire_env * fire_flick)
			)

			# Fiery ignition flash burst (0.0 .. 0.38s)
			if dt_i < 0.38:
				var fp: float = dt_i / 0.38
				var flash_a: float = sin(pow(fp, 0.55) * PI)
				var f_rad: float = lerpf(70.0, 265.0, pow(fp, 0.6)) * scale_ref
				_draw_soft_ellipse(brazier_px + Vector2(0.0, -24.0 * scale_ref), f_rad * 1.15, f_rad * 0.92, 0.0, Color(1.0, 0.64, 0.18, 0.62 * flash_a))
				_draw_soft_ellipse(brazier_px + Vector2(0.0, -18.0 * scale_ref), f_rad * 0.55, f_rad * 0.48, 0.0, Color(1.0, 0.95, 0.74, 0.72 * flash_a))

			# Rising fiery sparks erupting out of the burning scroll
			for sp_i: int in range(18):
				var sp_rate: float = 0.55 + _hash_f(sp_i, 1.9) * 0.45
				var sp_age: float = fposmod(dt_i * sp_rate + _hash_f(sp_i, 2.8), 1.0)
				if dt_i < (1.0 / sp_rate) and sp_age > dt_i * sp_rate:
					continue
				var sx: float = brazier_px.x + (_hash_f(sp_i, 3.7) - 0.5) * 0.16 * sz.x + sin(sp_age * 7.0 + float(sp_i)) * 24.0 * scale_ref + sp_age * 36.0 * scale_ref
				var sy: float = brazier_px.y - sp_age * 0.38 * sz.y
				var sa: float = smoothstep(0.0, 0.10, sp_age) * (1.0 - smoothstep(0.55, 1.0, sp_age)) * fire_env
				var sr: float = (1.8 + 2.2 * _hash_f(sp_i, 4.6)) * scale_ref
				draw_circle(Vector2(sx, sy), sr * 2.2, Color(1.0, 0.48, 0.10, 0.34 * sa))
				draw_circle(Vector2(sx, sy), sr * 0.85, Color(1.0, 0.92, 0.60, 0.92 * sa))

	func _draw_flame_tongue(base: Vector2, half_w: float, height: float, tip_sway: float, col: Color) -> void:
		if height <= 2.0 or half_w <= 1.0 or col.a <= 0.005:
			return
		var steps: int = 7
		var left_pts: PackedVector2Array = PackedVector2Array()
		var right_pts: PackedVector2Array = PackedVector2Array()
		for i: int in range(steps):
			var s: float = float(i) / float(steps)
			var w: float = half_w * sin(pow(1.0 - s, 0.78) * PI * 0.78) * (1.0 - s * 0.35)
			var cx: float = base.x + tip_sway * pow(s, 1.55) + sin(s * PI * 1.6) * tip_sway * 0.18
			var cy: float = base.y - height * s
			left_pts.append(Vector2(cx - w, cy))
			right_pts.append(Vector2(cx + w, cy))
		var poly: PackedVector2Array = PackedVector2Array()
		for pt: Vector2 in left_pts:
			poly.append(pt)
		poly.append(Vector2(base.x + tip_sway, base.y - height))
		for ri: int in range(right_pts.size() - 1, -1, -1):
			poly.append(right_pts[ri])
		draw_colored_polygon(poly, col)

	# 7. Shot 6: moonlight_crown
	func _draw_moonlight_crown(sz: Vector2, t: float) -> void:
		var bell_at: float = float(_anim.get("bell_at", 0.35))
		var crown_norm: Vector2 = _v2(_anim.get("crown_pos", [0.505, 0.535]), Vector2(0.505, 0.535))
		var win_norm: Vector2 = _v2(_anim.get("window_pos", [0.29, 0.08]), Vector2(0.29, 0.08))
		var crown_px: Vector2 = Vector2(crown_norm.x * sz.x, crown_norm.y * sz.y)
		var win_px: Vector2 = Vector2(win_norm.x * sz.x, win_norm.y * sz.y)
		var scale_ref: float = sz.y / 1080.0

		# Cathedral-bell harmonic shimmer right at bell_at
		var bell_shimmer: float = 0.0
		var dt_b: float = t - bell_at
		if dt_b >= 0.0 and dt_b < 4.5:
			bell_shimmer = exp(-dt_b * 0.95) * (0.55 + 0.45 * sin(dt_b * 8.8))

		var breath: float = 0.86 + 0.14 * sin(t * 0.72) + 0.24 * bell_shimmer
		var beam_dir: Vector2 = (crown_px - win_px).normalized()
		var beam_perp: Vector2 = Vector2(-beam_dir.y, beam_dir.x)
		var beam_end: Vector2 = win_px + beam_dir * (sz.length() * 0.92)

		# 3 layered volumetric silver-blue moonlight shafts
		var widths_top: Array[float] = [0.095 * sz.x, 0.058 * sz.x, 0.026 * sz.x]
		var widths_bot: Array[float] = [0.245 * sz.x, 0.155 * sz.x, 0.075 * sz.x]
		var alphas: Array[float] = [0.052, 0.058, 0.048]
		for li: int in range(3):
			var sw_top: float = widths_top[li] * (1.0 + 0.04 * sin(t * 0.6 + float(li)))
			var sw_bot: float = widths_bot[li] * (1.0 + 0.04 * sin(t * 0.6 + float(li)))
			var quad: PackedVector2Array = PackedVector2Array([
				win_px - beam_perp * sw_top,
				win_px + beam_perp * sw_top,
				beam_end + beam_perp * sw_bot,
				beam_end - beam_perp * sw_bot,
			])
			draw_colored_polygon(quad, Color(0.68, 0.80, 0.98, alphas[li] * breath))

		# Subtle cathedral-bell silver acoustic shimmer halo around the throne/crown
		if dt_b >= 0.0 and dt_b < 2.2:
			var bp: float = dt_b / 2.2
			var ba: float = (1.0 - bp) * (1.0 - bp) * 0.26
			_draw_ellipse_ring(crown_px, lerpf(36.0, 260.0, bp) * scale_ref, lerpf(28.0, 195.0, bp) * scale_ref, -0.15, 2.2 * scale_ref, Color(0.76, 0.87, 1.0, ba))

		# Slow traveling antique-gold specular gleam crawling across the tilted crown rim
		var cycle_u: float = fposmod(t * 0.24 + 0.15, 1.0)
		var gleam_env: float = sin(cycle_u * PI)
		var rim_x: float = lerpf(-0.042, 0.042, cycle_u) * sz.x
		var rim_y: float = (rim_x / maxf(1.0, sz.x)) * 0.18 * sz.y - absf(sin(cycle_u * PI)) * 0.012 * sz.y
		var gleam_pos: Vector2 = crown_px + Vector2(rim_x, rim_y)
		_draw_soft_ellipse(gleam_pos, 26.0 * scale_ref, 12.0 * scale_ref, 0.18, Color(0.98, 0.82, 0.44, 0.34 * gleam_env))
		_draw_glint_star(gleam_pos, (16.0 + 12.0 * gleam_env) * scale_ref, 0.85 * gleam_env, 0.18, Color(1.0, 0.90, 0.62))

	# 8. Shot 7: hand_coins_slam (08_merc_hand.png)
	func _draw_hand_coins_slam(sz: Vector2, t: float) -> void:
		var impact_at: float = float(_anim.get("impact_at", 0.28))
		var lightning_at: float = float(_anim.get("lightning_at", 2.4))
		var pouch_norm: Vector2 = _v2(_anim.get("pouch_pos", [0.81, 0.66]), Vector2(0.81, 0.66))
		var candle_norm: Vector2 = _v2(_anim.get("candle_pos", [0.555, 0.12]), Vector2(0.555, 0.12))
		var scale_ref: float = sz.y / 1080.0

		# Warm flickering candle flame halo on candle_pos
		_draw_candle_halo(Vector2(candle_norm.x * sz.x, candle_norm.y * sz.y), sz.y * 0.048, t, 7.0, 0.96)

		# Double cold blue-white midnight lightning flash in top-left rain window + steel blade gleam
		var dt_l: float = t - lightning_at
		if dt_l >= 0.0 and dt_l < 0.72:
			var f1: float = sin(clampf(dt_l / 0.15, 0.0, 1.0) * PI) if dt_l < 0.15 else 0.0
			var f2: float = sin(clampf((dt_l - 0.20) / 0.34, 0.0, 1.0) * PI) * 1.15 if (dt_l >= 0.20 and dt_l < 0.54) else 0.0
			var l_int: float = clampf(maxf(f1 * 0.75, f2), 0.0, 1.0)
			if l_int > 0.01:
				var win_rect: Rect2 = Rect2(0.13 * sz.x, 0.0, 0.30 * sz.x, 0.30 * sz.y)
				draw_rect(win_rect, Color(0.76, 0.88, 1.0, 0.48 * l_int), true)
				_draw_soft_ellipse(
					win_rect.position + win_rect.size * Vector2(0.50, 0.45),
					win_rect.size.x * 0.72, win_rect.size.y * 0.82, 0.0,
					Color(0.82, 0.92, 1.0, 0.42 * l_int)
				)
				# Subtle cold spill light across upper-left rain & blade
				_draw_soft_ellipse(
					Vector2(0.24 * sz.x, 0.38 * sz.y),
					0.32 * sz.x, 0.36 * sz.y, -0.25,
					Color(0.70, 0.84, 1.0, 0.14 * l_int)
				)
			# Cold steel gleam zipping down the notched iron sword blade on the left: (0.45, 0.36) -> (0.04, 0.78)
			if dt_l >= 0.04 and dt_l < 0.56:
				var gp: float = clampf((dt_l - 0.04) / 0.52, 0.0, 1.0)
				var b_from: Vector2 = Vector2(0.45 * sz.x, 0.36 * sz.y)
				var b_to: Vector2 = Vector2(0.04 * sz.x, 0.78 * sz.y)
				var b_pos: Vector2 = b_from.lerp(b_to, gp)
				var b_dir: Vector2 = (b_to - b_from).normalized()
				var ga: float = sin(gp * PI)
				draw_line(b_pos - b_dir * (48.0 * scale_ref), b_pos + b_dir * (48.0 * scale_ref), Color(0.86, 0.94, 1.0, 0.75 * ga), maxf(2.0, 4.0 * scale_ref), true)
				_draw_glint_star(b_pos, 26.0 * scale_ref, 0.92 * ga, -0.78, Color(0.88, 0.95, 1.0))

		# Mercenary hand puppet (08_merc_hand.png, height 0.68 * sz.y, wrist pivot (0.88, 0.12))
		var hand_norm: Vector2 = Vector2(0.91, 0.06)
		var hand_rot: float = 0.0
		var slam_prox: float = 1.0
		if t < impact_at:
			var p: float = clampf(t / maxf(0.01, impact_at), 0.0, 1.0)
			var sweep: float = pow(p, 1.8)
			hand_norm = Vector2(1.12, -0.10).lerp(Vector2(0.91, 0.06), sweep)
			hand_rot = lerpf(0.14, 0.0, sweep)
			slam_prox = sweep
		elif t < impact_at + 0.16:
			var bp: float = (t - impact_at) / 0.16
			var reb: float = sin(bp * PI)
			hand_norm = Vector2(0.91 + 0.008 * reb, 0.06 - 0.010 * reb)
			hand_rot = 0.014 * reb
			slam_prox = 1.0 - 0.12 * reb
		else:
			var dt_h: float = t - (impact_at + 0.16)
			hand_norm = Vector2(0.91, 0.06 + sin(dt_h * 1.55) * 0.0024)
			hand_rot = sin(dt_h * 1.15) * 0.004
			slam_prox = 1.0

		# Soft dark drop shadow underneath hand tightening into map on slam
		var palm_px: Vector2 = Vector2((hand_norm.x - 0.14) * sz.x, (hand_norm.y + 0.34) * sz.y)
		_draw_soft_ellipse(
			palm_px + Vector2(lerpf(36.0, 6.0, slam_prox), lerpf(42.0, 12.0, slam_prox)) * scale_ref,
			lerpf(0.18, 0.12, slam_prox) * sz.x,
			lerpf(0.14, 0.085, slam_prox) * sz.y,
			-0.22,
			Color(0.03, 0.02, 0.01, lerpf(0.18, 0.50, slam_prox))
		)

		if _sprite_tex != null:
			var aspect: float = float(_sprite_tex.get_width()) / maxf(1.0, float(_sprite_tex.get_height()))
			var dh: float = 0.68 * sz.y
			var dw: float = dh * aspect
			var hand_px: Vector2 = Vector2(hand_norm.x * sz.x, hand_norm.y * sz.y)
			_draw_sprite_pivoted(_sprite_tex, hand_px, Vector2(dw, dh), Vector2(0.88, 0.12), hand_rot, Color(1.0, 0.96, 0.90, 1.0))

		# 9 hand-drawn tarnished medieval silver coins bursting from pouch_pos across bottom-right map
		if t >= impact_at:
			var coin_targets: Array[Vector2] = [
				Vector2(0.680, 0.700),
				Vector2(0.720, 0.755),
				Vector2(0.758, 0.678),
				Vector2(0.782, 0.732),
				Vector2(0.830, 0.708),
				Vector2(0.865, 0.758),
				Vector2(0.702, 0.798),
				Vector2(0.768, 0.792),
				Vector2(0.828, 0.786),
			]
			for ci: int in range(coin_targets.size()):
				var delay: float = float(ci) * 0.012
				var dt_c: float = t - impact_at - delay
				if dt_c < 0.0:
					continue
				var target_n: Vector2 = coin_targets[ci]
				var d1: float = 0.24 + _hash_f(ci, 1.2) * 0.09
				var d2: float = 0.15 + _hash_f(ci, 2.3) * 0.06
				var d3: float = 0.09 + _hash_f(ci, 3.4) * 0.04
				var arc_h: float = 0.045 + _hash_f(ci, 4.5) * 0.048
				var pos_n: Vector2 = target_n
				var height_n: float = 0.0
				var spin_ang: float = _hash_f(ci, 5.6) * TAU
				if dt_c < d1:
					var u1: float = dt_c / d1
					pos_n = pouch_norm.lerp(pouch_norm.lerp(target_n, 0.64), u1)
					height_n = arc_h * sin(u1 * PI)
					spin_ang += dt_c * 14.0
				elif dt_c < d1 + d2:
					var u2: float = (dt_c - d1) / d2
					pos_n = pouch_norm.lerp(target_n, 0.64).lerp(pouch_norm.lerp(target_n, 0.90), u2)
					height_n = arc_h * 0.38 * sin(u2 * PI)
					spin_ang += d1 * 14.0 + (dt_c - d1) * 8.0
				elif dt_c < d1 + d2 + d3:
					var u3: float = (dt_c - d1 - d2) / d3
					pos_n = pouch_norm.lerp(target_n, 0.90).lerp(target_n, u3)
					height_n = arc_h * 0.13 * sin(u3 * PI)
					spin_ang += d1 * 14.0 + d2 * 8.0 + (dt_c - d1 - d2) * 3.5
				else:
					pos_n = target_n
					height_n = 0.0

				var ground_px: Vector2 = Vector2(pos_n.x * sz.x, pos_n.y * sz.y)
				var coin_px: Vector2 = ground_px + Vector2(0.0, -height_n * sz.y)
				var c_rad: float = (18.5 + 4.8 * _hash_f(ci, 6.7)) * scale_ref
				var tilt: float = lerpf(0.54, 0.68, _hash_f(ci, 7.8))
				if height_n > 0.002:
					tilt = clampf(0.42 + 0.45 * absf(cos(spin_ang)), 0.28, 0.88)

				# Cast shadow on parchment
				var sh_scale: float = clampf(1.0 - height_n * 3.2, 0.55, 1.0)
				_draw_soft_ellipse(
					ground_px + Vector2(4.5, 4.0) * scale_ref,
					c_rad * 1.18 * sh_scale, c_rad * tilt * 1.18 * sh_scale, 0.0,
					Color(0.04, 0.03, 0.02, 0.56 * sh_scale)
				)
				# Chunky hand-inked candlelit tarnished silver coin
				draw_set_transform(coin_px, (float(ci) - 4.0) * 0.05, Vector2(c_rad, c_rad * tilt))
				draw_circle(Vector2(0.0, 0.14), 1.06, Color(0.10, 0.08, 0.06, 0.96))
				draw_circle(Vector2.ZERO, 1.08, Color(0.09, 0.07, 0.06, 0.98))
				draw_circle(Vector2.ZERO, 0.92, Color(0.62, 0.60, 0.57, 0.98))
				draw_circle(Vector2(-0.10, -0.10), 0.74, Color(0.80, 0.77, 0.72, 0.94))
				draw_arc(Vector2.ZERO, 0.62, 0.0, TAU, 18, Color(0.32, 0.30, 0.28, 0.82), 0.11, true)
				draw_arc(Vector2.ZERO, 0.84, -PI * 0.88, -PI * 0.20, 12, Color(1.00, 0.94, 0.80, 0.90), 0.14, true)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

				# Occasional subtle metallic glint on settled coins
				var glint_cycle: float = fposmod(t - impact_at + float(ci) * 0.47, 2.5)
				if height_n <= 0.001 and glint_cycle < 0.28:
					var ga_c: float = sin((glint_cycle / 0.28) * PI)
					_draw_glint_star(coin_px + Vector2(-c_rad * 0.28, -c_rad * tilt * 0.25), 11.0 * scale_ref, ga_c * 0.65, 0.3, Color(1.0, 0.95, 0.82))

	# 9. Shot 8: sword_plunge (00_sword.png)
	func _draw_sword_plunge(sz: Vector2, t: float) -> void:
		var plunge_start: float = float(_anim.get("plunge_start", 0.14))
		var impact_at: float = float(_anim.get("impact_at", 0.30))
		var land_norm: Vector2 = _v2(_anim.get("land_pos", [0.585, 0.725]), Vector2(0.585, 0.725))
		var land_px: Vector2 = Vector2(land_norm.x * sz.x, land_norm.y * sz.y)
		var scale_ref: float = sz.y / 1080.0

		if t < plunge_start:
			return

		var sw_norm: Vector2 = land_norm
		var sw_rot: float = 0.0
		var plunging: bool = (t < impact_at)

		if plunging:
			var p: float = clampf((t - plunge_start) / maxf(0.01, impact_at - plunge_start), 0.0, 1.0)
			var accel: float = pow(p, 2.2)
			sw_norm = Vector2(lerpf(land_norm.x + 0.032, land_norm.x, accel), lerpf(-0.08, land_norm.y, accel))
			sw_rot = lerpf(0.04, 0.0, accel)
		else:
			var dt_i: float = t - impact_at
			sw_norm = land_norm
			if dt_i < 0.24:
				sw_rot = 0.008 * sin(dt_i * 98.0) * exp(-dt_i * 13.5)

		# Ground contact shadow & impact socket once struck
		if not plunging:
			_draw_soft_ellipse(land_px + Vector2(0.0, 4.0 * scale_ref), 38.0 * scale_ref, 12.0 * scale_ref, 0.0, Color(0.03, 0.02, 0.015, 0.65))

		# Impact shockwave ring & stone dust puffs (behind/around blade tip)
		if not plunging:
			var dt_imp: float = t - impact_at
			if dt_imp < 0.62:
				var rp: float = clampf(dt_imp / 0.62, 0.0, 1.0)
				var ra: float = (1.0 - rp) * (1.0 - rp)
				var rx: float = lerpf(24.0, 290.0, pow(rp, 0.65)) * scale_ref
				var ry: float = rx * 0.26
				_draw_ellipse_ring(land_px, rx, ry, 0.0, 4.5 * scale_ref, Color(0.96, 0.84, 0.56, 0.72 * ra))
				_draw_ellipse_ring(land_px, rx * 1.24, ry * 1.24, 0.0, 2.5 * scale_ref, Color(0.74, 0.66, 0.54, 0.44 * ra))

			# 12 dark stone dust puffs billowing outward left & right from land_pos
			if dt_imp < 1.55:
				for di: int in range(12):
					var dp: float = clampf(dt_imp / (0.85 + _hash_f(di, 1.1) * 0.65), 0.0, 1.0)
					var side: float = -1.0 if (di % 2 == 0) else 1.0
					var spread_x: float = side * lerpf(22.0, 175.0, _hash_f(di, 2.2)) * pow(dp, 0.65) * scale_ref
					var lift_y: float = -lerpf(12.0, 68.0, _hash_f(di, 3.3)) * sin(dp * PI * 0.72) * scale_ref
					var da: float = smoothstep(0.0, 0.12, dp) * (1.0 - smoothstep(0.35, 1.0, dp))
					var dr: float = lerpf(16.0, 56.0, dp) * (0.75 + 0.5 * _hash_f(di, 4.4)) * scale_ref
					_draw_soft_ellipse(
						land_px + Vector2(spread_x, lift_y), dr * 1.25, dr * 0.78, side * 0.2,
						Color(0.26, 0.22, 0.18, 0.42 * da)
					)

		# Broadsword sprite (00_sword.png, height 0.63 * sz.y, blade tip pivot (0.34, 0.95))
		if _sprite_tex != null:
			var aspect: float = float(_sprite_tex.get_width()) / maxf(1.0, float(_sprite_tex.get_height()))
			var dh: float = 0.63 * sz.y
			var dw: float = dh * aspect
			var sw_px: Vector2 = Vector2(sw_norm.x * sz.x, sw_norm.y * sz.y)
			if plunging:
				# Subtle vertical motion-blur trail ghost during high-speed plunge
				_draw_sprite_pivoted(_sprite_tex, sw_px + Vector2(0.0, -34.0 * scale_ref), Vector2(dw, dh), Vector2(0.34, 0.95), sw_rot, Color(0.95, 0.92, 0.86, 0.28))
			_draw_sprite_pivoted(_sprite_tex, sw_px, Vector2(dw, dh), Vector2(0.34, 0.95), sw_rot, Color.WHITE)

		# Foreground impact sparks & steel edge flash right on impact_at
		if not plunging:
			var dt_imp2: float = t - impact_at
			# 24 bright golden-white sparks erupting outward from land_pos
			if dt_imp2 < 1.25:
				for si: int in range(24):
					var life_s: float = 0.55 + _hash_f(si, 5.5) * 0.62
					if dt_imp2 > life_s:
						continue
					var us: float = dt_imp2 / life_s
					var ang: float = lerpf(-PI * 0.92, -PI * 0.08, _hash_f(si, 6.6))
					var spd: float = lerpf(180.0, 520.0, _hash_f(si, 7.7)) * scale_ref
					var vx: float = cos(ang) * spd
					var vy: float = sin(ang) * spd
					var grav: float = 760.0 * scale_ref
					var sp_p: Vector2 = land_px + Vector2(vx * dt_imp2, vy * dt_imp2 + 0.5 * grav * dt_imp2 * dt_imp2)
					var vel_v: Vector2 = Vector2(vx, vy + grav * dt_imp2)
					var trail_p: Vector2 = sp_p - vel_v * 0.032
					var sa: float = (1.0 - smoothstep(0.35, 1.0, us))
					draw_line(trail_p, sp_p, Color(1.0, 0.60, 0.16, 0.72 * sa), maxf(1.5, 2.6 * scale_ref), true)
					draw_line(trail_p.lerp(sp_p, 0.45), sp_p, Color(1.0, 0.96, 0.82, 0.96 * sa), maxf(1.2, 1.8 * scale_ref), true)

			# Brief steel edge flash sweeping up along the planted blade
			if dt_imp2 < 0.40:
				var fp: float = dt_imp2 / 0.40
				var fa: float = sin(fp * PI)
				var blade_p: Vector2 = land_px + Vector2(0.015 * sz.x * fp, -0.44 * sz.y * fp)
				_draw_soft_ellipse(land_px, 64.0 * scale_ref * (1.0 - fp * 0.4), 32.0 * scale_ref, 0.0, Color(1.0, 0.88, 0.58, 0.55 * fa))
				_draw_glint_star(blade_p, 34.0 * scale_ref, 0.92 * fa, 0.08, Color(1.0, 0.96, 0.84))

	# 10. Shot 9: dawn_march
	func _draw_dawn_march(sz: Vector2, t: float) -> void:
		var horn_at: float = float(_anim.get("horn_at", 0.65))
		var sun_norm: Vector2 = _v2(_anim.get("sun_pos", [0.71, 0.18]), Vector2(0.71, 0.18))
		var sun_px: Vector2 = Vector2(sun_norm.x * sz.x, sun_norm.y * sz.y)
		var scale_ref: float = sz.y / 1080.0

		# Warm golden dawn sun-rays fanning out & brightening as dawn horn echoes
		var horn_glow: float = 0.45 + 0.55 * smoothstep(horn_at - 0.15, horn_at + 2.2, t)
		var sun_breath: float = 0.90 + 0.10 * sin(t * 0.85)
		_draw_soft_ellipse(sun_px, 240.0 * scale_ref, 195.0 * scale_ref, 0.0, Color(1.0, 0.78, 0.42, 0.24 * horn_glow * sun_breath))
		_draw_soft_ellipse(sun_px, 110.0 * scale_ref, 95.0 * scale_ref, 0.0, Color(1.0, 0.92, 0.70, 0.28 * horn_glow * sun_breath))

		var ray_angles: Array[float] = [1.85, 2.08, 2.28, 2.48, 2.68, 1.42, 1.12]
		for ri: int in range(ray_angles.size()):
			var base_ang: float = ray_angles[ri] + sin(t * 0.45 + float(ri) * 1.3) * 0.025
			var ray_len: float = sz.length() * (0.72 if ri < 5 else 0.55)
			var spread: float = 0.032 + 0.014 * _hash_f(ri, 3.1)
			var dir_a: Vector2 = Vector2(cos(base_ang - spread), sin(base_ang - spread))
			var dir_b: Vector2 = Vector2(cos(base_ang + spread), sin(base_ang + spread))
			var near_r: float = 28.0 * scale_ref
			var quad: PackedVector2Array = PackedVector2Array([
				sun_px + dir_a * near_r,
				sun_px + dir_b * near_r,
				sun_px + dir_b * ray_len,
				sun_px + dir_a * ray_len,
			])
			var ra: float = (0.048 if ri < 5 else 0.034) * horn_glow * (0.78 + 0.22 * sin(t * 0.95 + float(ri) * 1.9))
			draw_colored_polygon(quad, Color(1.0, 0.84, 0.52, ra))

		# Animated curling pale-warm chimney hearth smoke rising steadily from distant frontier town
		var chim_var: Variant = _anim.get("chimneys", [])
		if chim_var is Array:
			var chim_arr: Array = chim_var as Array
			for ci: int in range(chim_arr.size()):
				var ch_norm: Vector2 = _v2(chim_arr[ci], Vector2(0.75, 0.305))
				var ch_px: Vector2 = Vector2(ch_norm.x * sz.x, ch_norm.y * sz.y)
				_draw_smoke_column(
					ch_px, sz, t, 80 + ci, 10, 0.16, -0.032,
					Color(0.92, 0.88, 0.82, 0.28), 11.0 * scale_ref, 0.24
				)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var tree: SceneTree = get_tree()
	var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
	if bgm != null:
		bgm.call("stop_bgm", 0.6)

	_is_replay = GameSession.intro_replay or not (GameSession.active_campaign is CampaignWorld)
	if not _is_replay:
		campaign = GameSession.active_campaign as CampaignWorld

	_registry = DataRegistry.new()
	_registry.load_all()

	_data = load_intro_data()
	_cps = float(_data.get("chars_per_second", 8.5))
	_line_gap = float(_data.get("line_gap", 0.55))
	_image_dir = String(_data.get("image_dir", "res://assets/cinematic_2d/"))
	_sprite_dir = String(_data.get("sprite_dir", "res://assets/cinematic_2d/sprites/"))
	_audio_dir = String(_data.get("audio_dir", CINE_AUDIO_DIR))

	_font_bold = UITheme.font_bold()
	_font_body = load(FONT_BODY_PATH) as Font
	if _font_body == null:
		_font_body = _font_bold

	_plate_shader = load(PLATE_SHADER_PATH) as Shader
	_grain_tex = ViewAssetUtils.load_texture(GRAIN_TEX_PATH)

	_build_stage()
	_build_ui()
	_build_audio()

	cuts = build_cuts()
	if cuts.is_empty():
		_finish_now()
		return

	_preload_plates()
	_begin_cut(0, false)
	_apply_frame(0.0)


func _exit_tree() -> void:
	_stop_all_audio()


static func load_intro_data() -> Dictionary:
	var f: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("CampaignIntro2DView: cannot open %s" % DATA_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("CampaignIntro2DView: invalid JSON in %s" % DATA_PATH)
		return {}
	return parsed as Dictionary


# =========================================================================
# Timeline & Placeholder Resolution
# =========================================================================

func build_cuts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var player: CampaignParty = campaign.player if (not _is_replay and campaign != null) else null
	var company_name: String = ""
	var town_name: String = ""
	if player != null:
		company_name = player.name_zh.strip_edges()
		town_name = _nearest_town_name(player.pos).strip_edges()
	var company_resolved: String = company_name if not company_name.is_empty() else "无名佣兵团"
	var town_resolved: String = town_name if not town_name.is_empty() else "城"

	for shot_var: Variant in _data.get("shots", []) as Array:
		var shot: Dictionary = shot_var as Dictionary
		var cut: Dictionary = shot.duplicate(true)
		var kind: String = String(shot.get("type", "scene"))
		var sid: String = String(shot.get("id", ""))
		cut["type"] = kind
		cut["place"] = _substitute_placeholders(String(shot.get("place", "")), company_resolved, town_resolved)

		var zh: Array[String] = []
		for l_var: Variant in shot.get("lines", []) as Array:
			zh.append(_substitute_placeholders(String(l_var), company_resolved, town_resolved))

		var en: Array[String] = []
		for e_var: Variant in shot.get("lines_en", []) as Array:
			en.append(String(e_var))

		var vo_ids: Array[String] = []
		var line_count: int = maxi(zh.size(), en.size())
		for i: int in range(line_count):
			vo_ids.append("vo_%s_%d" % [sid, i])

		var sched: Array[Dictionary] = _schedule(zh, en, vo_ids, float(shot.get("line_start", 0.8)))
		var tail_pad: float = float(shot.get("tail_pad", 1.1))
		cut["schedule"] = sched
		cut["duration"] = maxf(float(shot.get("min_duration", 6.0)), _schedule_end(sched) + tail_pad)

		if kind == "departure" and player != null:
			var fdef: Dictionary = _registry.get_faction(player.faction_id)
			var fname: String = String(fdef.get("name_zh", ""))
			if not fname.is_empty() and not town_name.is_empty():
				cut["sub"] = "自%s · %s启程" % [fname, town_name]
			elif not fname.is_empty():
				cut["sub"] = "自%s启程" % fname
			else:
				cut["sub"] = ""
		elif not cut.has("sub"):
			cut["sub"] = ""
		out.append(cut)
	return out


static func _substitute_placeholders(text: String, company_or_default: String, town_or_gate: String) -> String:
	return text.replace("{company_or_default}", company_or_default).replace("{town_or_gate}", town_or_gate)


func _schedule(zh: Array[String], en: Array[String], vo_ids: Array[String], start: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t: float = start
	var count: int = maxi(zh.size(), en.size())
	for i: int in range(count):
		var z: String = zh[i] if i < zh.size() else ""
		var e: String = en[i] if i < en.size() else ""
		var vid: String = vo_ids[i] if i < vo_ids.size() else ""
		var vo_len: float = 0.0
		var st: AudioStream = _load_stream(vid, false) if not vid.is_empty() else null
		if st != null:
			vo_len = st.get_length()
		var read_est: float = float(z.length()) / maxf(1.0, _cps)
		var dur: float = maxf(maxf(vo_len, read_est), 2.4)
		out.append({
			"zh": z,
			"en": e,
			"vo": vid if st != null else "",
			"start": t,
			"dur": dur,
		})
		t += dur + _line_gap
	return out


static func _schedule_end(sched: Array[Dictionary]) -> float:
	if sched.is_empty():
		return 0.0
	var last: Dictionary = sched[sched.size() - 1]
	return float(last["start"]) + float(last["dur"])


func _nearest_town_name(pos: Vector2) -> String:
	if campaign == null:
		return ""
	var best: String = ""
	var best_d: float = INF
	for s: CampaignSettlement in campaign.settlements:
		if s.kind == "town":
			var d: float = s.pos.distance_squared_to(pos)
			if d < best_d:
				best_d = d
				best = s.name_zh
	return best


func _preload_plates() -> void:
	for cut: Dictionary in cuts:
		var img_name: String = String(cut.get("image", ""))
		if not img_name.is_empty():
			_get_plate_texture(img_name)
		var anim: Dictionary = cut.get("anim", {}) as Dictionary
		var spr_name: String = String(anim.get("sprite", ""))
		if not spr_name.is_empty():
			_get_sprite_texture(spr_name)


func _get_plate_texture(img_name: String) -> Texture2D:
	if img_name.is_empty():
		return null
	if _plate_textures.has(img_name):
		return _plate_textures[img_name] as Texture2D
	var full_path: String = _image_dir + img_name
	var tex: Texture2D = ViewAssetUtils.load_texture(full_path)
	if tex != null:
		_plate_textures[img_name] = tex
	return tex


func _get_sprite_texture(sprite_name: String) -> Texture2D:
	if sprite_name.is_empty():
		return null
	if _sprite_textures.has(sprite_name):
		return _sprite_textures[sprite_name] as Texture2D
	var full_path: String = _sprite_dir + sprite_name
	var tex: Texture2D = ViewAssetUtils.load_texture(full_path)
	if tex != null:
		_sprite_textures[sprite_name] = tex
	return tex


func get_active_action_layer() -> Intro2DActionLayer:
	return _action_curr


# =========================================================================
# Shot Setup & Transitions
# =========================================================================

func _begin_cut(index: int, use_transition: bool, fast_manual: bool = false) -> void:
	var prev_idx: int = _cut_index
	var prev_time: float = _cut_time
	var prev_tex: Texture2D = _curr_tex
	var prev_overscan: float = _curr_overscan
	var prev_cut_dict: Dictionary = cuts[prev_idx] if (_has_active_cut and prev_idx >= 0 and prev_idx < cuts.size()) else {}

	_cut_index = clampi(index, 0, cuts.size() - 1)
	_cut_time = 0.0
	_sfx_fired.clear()
	_vo_fired.clear()
	if _vo != null:
		_vo.stop()
	for p: AudioStreamPlayer in _sfx:
		p.stop()

	var cut: Dictionary = cuts[_cut_index]
	var fx: Dictionary = cut.get("fx", {}) as Dictionary
	var anim: Dictionary = cut.get("anim", {}) as Dictionary
	var vp: Vector2 = _get_vp_size()

	_curr_tex = _get_plate_texture(String(cut.get("image", "")))
	_curr_overscan = _compute_shot_overscan(cut, _curr_tex, vp)
	_plate_curr.texture = _curr_tex
	_plate_curr.visible = true
	_apply_fx_to_material(_mat_curr, fx, vp)
	if _action_curr != null:
		_action_curr.configure(anim, _get_sprite_texture(String(anim.get("sprite", ""))))
		_action_curr.set_state(0.0)
		_action_curr.visible = true
		_action_curr.modulate.a = 1.0

	_trans_type = String(cut.get("transition", "crossfade"))
	_trans_dur = maxf(0.05, float(cut.get("transition_dur", 0.6)))
	if fast_manual:
		_trans_dur = minf(_trans_dur, 0.55)

	if use_transition and _has_active_cut and prev_tex != null and not prev_cut_dict.is_empty():
		_prev_cut = prev_cut_dict
		_prev_cut_index = prev_idx
		_prev_cut_time = prev_time
		_prev_tex = prev_tex
		_prev_overscan = prev_overscan
		_plate_prev.texture = _prev_tex
		_plate_prev.visible = true
		_apply_fx_to_material(_mat_prev, _prev_cut.get("fx", {}) as Dictionary, vp)
		_mat_prev.set_shader_parameter("wipe_mode", 0)
		_mat_prev.set_shader_parameter("wipe_progress", 1.0)
		if _action_prev != null:
			var prev_anim: Dictionary = _prev_cut.get("anim", {}) as Dictionary
			_action_prev.configure(prev_anim, _get_sprite_texture(String(prev_anim.get("sprite", ""))))
			_action_prev.set_state(_prev_cut_time)
			_action_prev.visible = true
			_action_prev.modulate.a = 1.0
		_trans_active = true
	else:
		_prev_cut = {}
		_prev_cut_index = -1
		_prev_cut_time = 0.0
		_prev_tex = null
		_plate_prev.visible = false
		if _action_prev != null:
			_action_prev.configure({}, null)
			_action_prev.visible = false
		_trans_active = false
		_mat_curr.set_shader_parameter("wipe_mode", 0)
		_mat_curr.set_shader_parameter("wipe_progress", 1.0)

	_has_active_cut = true
	_particles.set_preset(String(fx.get("particles", "")), not use_transition)
	_set_bgm(String(cut.get("bgm", "")))
	_set_ambience(String(cut.get("ambience", "")))

	var kind: String = String(cut.get("type", "scene"))
	var era_txt: String = String(cut.get("era", ""))
	_era_label.text = era_txt
	_era_label.visible = not era_txt.is_empty()
	_place_label.text = String(cut.get("place", ""))
	_sub_label.text = String(cut.get("sub", ""))
	_sub_label.visible = not _sub_label.text.is_empty()
	_chapter_box.visible = (kind != "title")
	_title_box.visible = (kind == "title")
	if kind == "title":
		_title_zh.text = String(cut.get("title_zh", "空   冕"))
		_title_en.text = String(cut.get("title_en", "THE EMPTY CROWN"))
	_sub_zh.text = ""
	_sub_en.text = ""


func _apply_fx_to_material(mat: ShaderMaterial, fx: Dictionary, vp: Vector2) -> void:
	if mat == null:
		return
	mat.set_shader_parameter("candle_flicker", float(fx.get("candle_flicker", 0.0)))
	mat.set_shader_parameter("heat_shimmer", float(fx.get("heat_shimmer", 0.0)))
	mat.set_shader_parameter("wind_wave", float(fx.get("wind_wave", 0.0)))
	mat.set_shader_parameter("tint", Color.from_string(String(fx.get("tint", "#FFFFFF")), Color.WHITE))
	mat.set_shader_parameter("tint_amount", float(fx.get("tint_amount", 0.0)))
	mat.set_shader_parameter("saturation", float(fx.get("saturation", 1.0)))
	mat.set_shader_parameter("contrast", float(fx.get("contrast", 1.08)))
	mat.set_shader_parameter("vignette", float(fx.get("vignette", 0.55)))
	mat.set_shader_parameter("paper_amount", float(fx.get("paper_amount", 0.09)))
	mat.set_shader_parameter("aspect", Vector2(vp.x / maxf(1.0, vp.y), 1.0))


# =========================================================================
# Main Loop & Public API
# =========================================================================

func _process(delta: float) -> void:
	if _done or cuts.is_empty():
		return
	if Input.is_physical_key_pressed(KEY_ESCAPE) and not _ending:
		_skip_hold += delta
		if _skip_hold >= SKIP_HOLD_SECONDS:
			skip_all()
	else:
		_skip_hold = maxf(0.0, _skip_hold - delta * 2.5)
	advance_time(delta, true)


func _unhandled_input(event: InputEvent) -> void:
	if _done or _ending:
		return
	var go_next: bool = false
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		go_next = k.pressed and not k.echo and (k.keycode == KEY_SPACE or k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		go_next = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	if go_next:
		next_shot()
		get_viewport().set_input_as_handled()


func next_shot() -> void:
	if cuts.is_empty() or _ending or _done:
		return
	if _cut_index >= cuts.size() - 1:
		_start_ending()
		return
	_begin_cut(_cut_index + 1, true, true)
	_apply_frame(0.0)


func skip_all() -> void:
	_start_ending()


func seek(index: int, time: float) -> void:
	if cuts.is_empty():
		return
	_ending = false
	_done = false
	_end_time = 0.0
	_begin_cut(clampi(index, 0, cuts.size() - 1), false)
	_cut_time = maxf(0.0, time)
	var sched: Array = cuts[_cut_index].get("schedule", []) as Array
	for i: int in range(sched.size()):
		var ln: Dictionary = sched[i] as Dictionary
		if float(ln["start"]) <= _cut_time:
			_vo_fired[i] = true
	var sfx_list: Array = cuts[_cut_index].get("sfx", []) as Array
	for i: int in range(sfx_list.size()):
		var s: Dictionary = sfx_list[i] as Dictionary
		if float(s.get("at", 0.0)) <= _cut_time:
			_sfx_fired[i] = true
	_apply_frame(0.0)


func advance_time(delta: float, _keep_responsive: bool = false) -> void:
	if _done or cuts.is_empty():
		return
	_clock += delta
	if _ending:
		_end_time += delta
		_cut_time += delta
		if _trans_active:
			_prev_cut_time += delta
		_apply_frame(delta)
		if _end_time >= END_FADE:
			_finish_now()
		return
	_cut_time += delta
	if _trans_active:
		_prev_cut_time += delta
	var duration: float = float(cuts[_cut_index].get("duration", 1.0))
	if _cut_time >= duration:
		if _cut_index + 1 >= cuts.size():
			_start_ending()
			_apply_frame(delta)
			return
		_begin_cut(_cut_index + 1, true, false)
	_apply_frame(delta)


func current_cut_index() -> int:
	return _cut_index


func is_finished() -> bool:
	return _done


func _start_ending() -> void:
	if not _ending:
		_ending = true
		_end_time = 0.0
		if _vo != null:
			_vo.stop()
		for p: AudioStreamPlayer in _sfx:
			p.stop()


func _finish_now() -> void:
	if _done:
		return
	_done = true
	_stop_all_audio()
	GameSession.intro_replay = false
	finished.emit()
	if not change_scene_on_finish or not is_inside_tree():
		return
	if _is_replay:
		get_tree().change_scene_to_file(MENU_SCENE_PATH)
	else:
		GameSession.has_saved_camera = false
		get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)


# =========================================================================
# Per-Frame Plate Animation, Transitions, Particles, Text & Audio
# =========================================================================

static func _ease(t: float) -> float:
	var c: float = clampf(t, 0.0, 1.0)
	return lerpf(c, 0.5 - 0.5 * cos(PI * c), 0.72)


func _get_vp_size() -> Vector2:
	if size.x > 1.0 and size.y > 1.0:
		return size
	var vp_node: Viewport = get_viewport()
	if vp_node != null:
		var r: Vector2 = vp_node.get_visible_rect().size
		if r.x > 1.0 and r.y > 1.0:
			return r
	return Vector2(1920.0, 1080.0)


func _compute_shot_overscan(cut: Dictionary, tex: Texture2D, vp: Vector2) -> float:
	var tw: float = float(tex.get_width()) if tex != null else 1920.0
	var th: float = float(tex.get_height()) if tex != null else 1080.0
	var base_scale: float = maxf(vp.x / maxf(1.0, tw), vp.y / maxf(1.0, th))
	var cover_w: float = tw * base_scale
	var cover_h: float = th * base_scale

	var cam: Dictionary = cut.get("cam", {}) as Dictionary
	var fx: Dictionary = cut.get("fx", {}) as Dictionary
	var z_from: float = float(cam.get("zoom_from", 1.04))
	var z_to: float = float(cam.get("zoom_to", 1.12))
	var p_from: Array = cam.get("pan_from", [0.0, 0.0]) as Array
	var p_to: Array = cam.get("pan_to", [0.0, 0.0]) as Array
	var r_from: float = float(cam.get("rot_from", 0.0))
	var r_to: float = float(cam.get("rot_to", 0.0))

	var shake_strength: float = float(fx.get("shake_strength", 0.0))
	var shake_px: float = shake_strength * (vp.y / 1080.0)
	var max_dx: float = (maxf(absf(float(p_from[0])), absf(float(p_to[0]))) + 0.004) * vp.x + shake_px
	var max_dy: float = (maxf(absf(float(p_from[1])), absf(float(p_to[1]))) + 0.0065) * vp.y + shake_px
	var max_rot_deg: float = maxf(absf(r_from), absf(r_to)) + 0.12 + shake_strength * 0.036
	var rot_rad: float = deg_to_rad(max_rot_deg)

	var hx: float = vp.x * 0.5 + max_dx
	var hy: float = vp.y * 0.5 + max_dy
	var cos_r: float = absf(cos(rot_rad))
	var sin_r: float = absf(sin(rot_rad))
	var rx: float = hx * cos_r + hy * sin_r
	var ry: float = hx * sin_r + hy * cos_r

	var min_total_zoom: float = maxf((2.0 * rx) / maxf(1.0, cover_w), (2.0 * ry) / maxf(1.0, cover_h)) + 0.012
	var min_cam_zoom: float = maxf(0.5, minf(z_from, z_to) - 0.004)
	return maxf(1.04, min_total_zoom / min_cam_zoom)


func _update_plate_transform(plate: TextureRect, tex: Texture2D, cut: Dictionary, cut_idx: int, cut_time: float, overscan: float, vp: Vector2) -> void:
	if plate == null or not plate.visible:
		return
	var tw: float = float(tex.get_width()) if tex != null else 1920.0
	var th: float = float(tex.get_height()) if tex != null else 1080.0
	var base_scale: float = maxf(vp.x / maxf(1.0, tw), vp.y / maxf(1.0, th))
	var cover_sz: Vector2 = Vector2(tw * base_scale, th * base_scale)

	var dur: float = maxf(0.01, float(cut.get("duration", 6.0)))
	var e: float = _ease(clampf(cut_time / dur, 0.0, 1.0))

	var cam: Dictionary = cut.get("cam", {}) as Dictionary
	var fx: Dictionary = cut.get("fx", {}) as Dictionary
	var z_from: float = float(cam.get("zoom_from", 1.04))
	var z_to: float = float(cam.get("zoom_to", 1.12))
	var p_from: Array = cam.get("pan_from", [0.0, 0.0]) as Array
	var p_to: Array = cam.get("pan_to", [0.0, 0.0]) as Array
	var r_from: float = float(cam.get("rot_from", 0.0))
	var r_to: float = float(cam.get("rot_to", 0.0))

	var zoom_v: float = lerpf(z_from, z_to, e)
	var pan_x: float = lerpf(float(p_from[0]), float(p_to[0]), e)
	var pan_y: float = lerpf(float(p_from[1]), float(p_to[1]), e)
	var rot_deg: float = lerpf(r_from, r_to, e)

	# Subtle organic breathing micro-drift
	var idx_f: float = float(cut_idx)
	var breath_x: float = sin(_clock * 0.43 + idx_f * 1.7) * 0.0022
	var breath_y: float = cos(_clock * 0.31 + idx_f * 2.3) * 0.0018
	var breath_rot: float = sin(_clock * 0.27 + idx_f * 0.9) * 0.08
	var breath_zoom: float = sin(_clock * 0.37 + idx_f * 1.1) * 0.003

	# Damped impact camera shake
	var shake_px: Vector2 = Vector2.ZERO
	var shake_rot: float = 0.0
	var shake_strength: float = float(fx.get("shake_strength", 0.0))
	if shake_strength > 0.0:
		var shake_at: float = float(fx.get("shake_at", 0.0))
		var dt_s: float = cut_time - shake_at
		if dt_s >= 0.0 and dt_s < 1.1:
			var env: float = exp(-dt_s * 6.2) * (1.0 - smoothstep(0.75, 1.1, dt_s))
			var scale_ref: float = vp.y / 1080.0
			var sx: float = (sin(dt_s * 53.0) * 0.65 + sin(dt_s * 89.0 + 1.2) * 0.35) * shake_strength * env * scale_ref
			var sy: float = (cos(dt_s * 47.0 + 0.7) * 0.65 + sin(dt_s * 79.0 + 2.4) * 0.35) * shake_strength * env * scale_ref
			shake_px = Vector2(sx, sy)
			shake_rot = sin(dt_s * 41.0 + 0.5) * (shake_strength * 0.032) * env

	# Subtle rhythmic gallop / march camera vertical micro-bob synced to hooves & stride
	var anim: Dictionary = cut.get("anim", {}) as Dictionary
	var anim_type: String = String(anim.get("type", ""))
	if anim_type == "steppe_gallop":
		var gallop_start: float = float(anim.get("gallop_start", 0.3))
		if cut_time >= gallop_start:
			var g_env: float = smoothstep(gallop_start, gallop_start + 0.35, cut_time)
			pan_y -= 0.0028 * absf(sin((cut_time - gallop_start) * 11.5)) * g_env
	elif anim_type == "dawn_march":
		var march_start: float = float(anim.get("march_start", 1.8))
		if cut_time >= march_start:
			var m_env: float = smoothstep(march_start, march_start + 0.50, cut_time)
			pan_y += 0.0025 * sin((cut_time - march_start) * 5.8) * m_env

	var effective_zoom: float = (zoom_v + breath_zoom) * overscan
	var pan_px: Vector2 = Vector2((pan_x + breath_x) * vp.x, (pan_y + breath_y) * vp.y)

	plate.size = cover_sz
	plate.pivot_offset = cover_sz * 0.5
	plate.position = (vp - cover_sz) * 0.5 + pan_px + shake_px
	plate.scale = Vector2(effective_zoom, effective_zoom)
	plate.rotation = deg_to_rad(rot_deg + breath_rot + shake_rot)
	if plate == _plate_curr and _action_curr != null:
		if _action_curr.position != Vector2.ZERO:
			_action_curr.position = Vector2.ZERO
		if _action_curr.size != cover_sz:
			_action_curr.size = cover_sz
	elif plate == _plate_prev and _action_prev != null:
		if _action_prev.position != Vector2.ZERO:
			_action_prev.position = Vector2.ZERO
		if _action_prev.size != cover_sz:
			_action_prev.size = cover_sz


func _apply_frame(delta: float) -> void:
	var cut: Dictionary = cuts[_cut_index]
	var vp: Vector2 = _get_vp_size()

	# 1. Update animated shader time & transforms on BOTH incoming and outgoing plates
	var aspect_v: Vector2 = Vector2(vp.x / maxf(1.0, vp.y), 1.0)
	_mat_curr.set_shader_parameter("time_sec", _clock)
	_mat_curr.set_shader_parameter("aspect", aspect_v)
	_update_plate_transform(_plate_curr, _curr_tex, cut, _cut_index, _cut_time, _curr_overscan, vp)
	if _action_curr != null:
		_action_curr.set_state(_cut_time)

	_flash_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	if _trans_active:
		var u: float = clampf(_cut_time / maxf(0.01, _trans_dur), 0.0, 1.0)
		if u >= 1.0:
			_trans_active = false
			_plate_prev.visible = false
			if _action_prev != null:
				_action_prev.visible = false
			if _action_curr != null:
				_action_curr.modulate.a = 1.0
			_mat_curr.set_shader_parameter("wipe_mode", 0)
			_mat_curr.set_shader_parameter("wipe_progress", 1.0)
		else:
			_mat_prev.set_shader_parameter("time_sec", _clock)
			_mat_prev.set_shader_parameter("aspect", aspect_v)
			_update_plate_transform(_plate_prev, _prev_tex, _prev_cut, _prev_cut_index, _prev_cut_time, _prev_overscan, vp)
			if _action_prev != null:
				_action_prev.set_state(_prev_cut_time)
			match _trans_type:
				"ink_wipe":
					var wp_ink: float = _ease(u)
					_mat_curr.set_shader_parameter("wipe_mode", 1)
					_mat_curr.set_shader_parameter("wipe_progress", wp_ink)
					if _action_curr != null:
						_action_curr.modulate.a = smoothstep(0.08, 0.90, wp_ink)
					if _action_prev != null:
						_action_prev.modulate.a = 1.0 - smoothstep(0.08, 0.90, wp_ink)
				"burn_flash":
					var wp_burn: float = _ease(u)
					_mat_curr.set_shader_parameter("wipe_mode", 2)
					_mat_curr.set_shader_parameter("wipe_progress", wp_burn)
					if _action_curr != null:
						_action_curr.modulate.a = smoothstep(0.08, 0.90, wp_burn)
					if _action_prev != null:
						_action_prev.modulate.a = 1.0 - smoothstep(0.08, 0.90, wp_burn)
					var bloom: float = sin(u * PI)
					_flash_rect.color = Color(1.0, 0.68, 0.26, bloom * bloom * 0.22)
				"smash_cut":
					_mat_curr.set_shader_parameter("wipe_mode", 0)
					_mat_curr.set_shader_parameter("wipe_progress", 1.0)
					_plate_prev.visible = false
					if _action_prev != null:
						_action_prev.visible = false
					if _action_curr != null:
						_action_curr.modulate.a = 1.0
					var slam_a: float = 1.0 if u < 0.35 else (1.0 - smoothstep(0.35, 1.0, u))
					_flash_rect.color = Color(0.01, 0.008, 0.006, slam_a)
				_:
					# "crossfade" or "fade"
					var fp: float = smoothstep(0.0, 1.0, u)
					_mat_curr.set_shader_parameter("wipe_mode", 0)
					_mat_curr.set_shader_parameter("wipe_progress", fp)
					if _action_curr != null:
						_action_curr.modulate.a = fp
					if _action_prev != null:
						_action_prev.modulate.a = 1.0 - fp
	else:
		_mat_curr.set_shader_parameter("wipe_mode", 0)
		_mat_curr.set_shader_parameter("wipe_progress", 1.0)
		if _action_curr != null:
			_action_curr.modulate.a = 1.0

	# 2. Step atmospheric particles
	_particles.step(delta)

	# 3. Update cinema text, audio cues, audio crossfades/ducking, and letterbox/curtain overlay
	_update_text(cut)
	_update_audio_cues(cut)
	_update_audio_mix(delta)
	_update_overlay(cut, vp)


func _update_text(cut: Dictionary) -> void:
	var dur: float = maxf(0.1, float(cut.get("duration", 6.0)))
	var tt: float = _cut_time
	var kind: String = String(cut.get("type", "scene"))
	var out_a: float = 1.0 - smoothstep(dur - 0.75, dur - 0.15, tt)
	var hs: float = 0.45 if _cut_index > 0 else 0.75
	var head_a: float = smoothstep(hs, hs + 0.85, tt) * out_a
	_era_label.modulate.a = head_a
	_era_rule.modulate.a = head_a
	_era_rule.custom_minimum_size.x = 240.0 * smoothstep(hs, hs + 1.35, tt)
	_place_label.modulate.a = smoothstep(hs + 0.25, hs + 1.1, tt) * out_a
	_sub_label.modulate.a = smoothstep(hs + 0.55, hs + 1.4, tt) * out_a * 0.9

	var sched: Array = cut.get("schedule", []) as Array
	var shown: bool = false
	for i: int in range(sched.size()):
		var ln: Dictionary = sched[i] as Dictionary
		var st: float = float(ln["start"])
		var en: float = st + float(ln["dur"])
		if tt >= st - 0.05 and tt < en + 0.42:
			_sub_zh.text = String(ln["zh"])
			_sub_en.text = String(ln["en"])
			var a: float = smoothstep(st - 0.05, st + 0.28, tt) * (1.0 - smoothstep(en + 0.04, en + 0.42, tt))
			_sub_zh.modulate.a = a
			_sub_en.modulate.a = a * 0.82
			shown = true
			break
	if not shown:
		_sub_zh.modulate.a = 0.0
		_sub_en.modulate.a = 0.0

	if kind == "title":
		var fade_out: float = 1.0 - smoothstep(dur - 1.0, dur - 0.15, tt)
		var anim_d: Dictionary = cut.get("anim", {}) as Dictionary
		var title_in: float = maxf(0.55, float(anim_d.get("impact_at", 0.30)) + 0.25)
		_title_zh.modulate.a = smoothstep(title_in, title_in + 1.15, tt) * fade_out
		var ea: float = smoothstep(title_in + 0.55, title_in + 1.65, tt) * fade_out
		_title_en.modulate.a = ea
		var rw: float = 240.0 * smoothstep(title_in + 0.35, title_in + 1.95, tt)
		_title_rule_l.custom_minimum_size.x = rw
		_title_rule_r.custom_minimum_size.x = rw
		_title_rule_l.modulate.a = ea
		_title_rule_r.modulate.a = ea
		# Subtle majestic slow presence scale
		var sc: float = lerpf(0.985, 1.035, clampf(tt / dur, 0.0, 1.0))
		_title_box.pivot_offset = _title_box.size * 0.5
		_title_box.scale = Vector2(sc, sc)


func _update_audio_cues(cut: Dictionary) -> void:
	if _ending:
		return
	var sched: Array = cut.get("schedule", []) as Array
	for i: int in range(sched.size()):
		if _vo_fired.has(i):
			continue
		var ln: Dictionary = sched[i] as Dictionary
		if _cut_time >= float(ln["start"]):
			_vo_fired[i] = true
			var vid: String = String(ln.get("vo", ""))
			if not vid.is_empty():
				var st: AudioStream = _load_stream(vid, false)
				if st != null:
					_vo.stream = st
					_vo.volume_db = VO_DB
					_vo.play()
	var list: Array = cut.get("sfx", []) as Array
	for i: int in range(list.size()):
		if _sfx_fired.has(i):
			continue
		var s: Dictionary = list[i] as Dictionary
		if _cut_time >= float(s.get("at", 0.0)):
			_sfx_fired[i] = true
			_play_sfx(String(s.get("id", "")), float(s.get("db", -8.0)))


func _update_overlay(cut: Dictionary, vp: Vector2) -> void:
	var bar_h: float = vp.y * BAR_RATIO
	var total_elapsed: float = _elapsed_before(_cut_index) + _cut_time
	var bar_in: float = smoothstep(0.0, 1.6, total_elapsed)
	_bar_top.size = Vector2(vp.x, bar_h * bar_in)
	_bar_top.position = Vector2.ZERO
	_bar_bottom.size = Vector2(vp.x, bar_h * bar_in)
	_bar_bottom.position = Vector2(0.0, vp.y - bar_h * bar_in)

	var black: float = 0.0
	if _cut_index == 0 and _trans_type == "fade":
		black = maxf(black, 1.0 - smoothstep(0.0, maxf(0.1, float(cut.get("transition_dur", 1.4))), _cut_time))
	if _ending:
		black = maxf(black, smoothstep(0.0, END_FADE, _end_time))
	_fade_rect.color = Color(0.012, 0.010, 0.008, black)

	var hold: float = clampf(_skip_hold / SKIP_HOLD_SECONDS, 0.0, 1.0)
	_skip_label.modulate.a = lerpf(0.42, 0.95, hold) * bar_in
	_skip_bar.size = Vector2(_skip_label.size.x * hold, 2.0)
	_skip_bar.position = _skip_label.position + Vector2(0.0, _skip_label.size.y + 3.0)


func _elapsed_before(index: int) -> float:
	var acc: float = 0.0
	for i: int in range(mini(index, cuts.size())):
		acc += float(cuts[i].get("duration", 1.0))
	return acc


# =========================================================================
# Stage & Cinema UI Construction (Zero StyleBoxFlat / Zero corner_radius)
# =========================================================================

func _build_stage() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.name = "BackdropBlack"
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.012, 0.010, 0.008, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	_stage = Control.new()
	_stage.name = "PlateStage"
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	_mat_prev = _make_plate_material()
	_mat_curr = _make_plate_material()

	_plate_prev = TextureRect.new()
	_plate_prev.name = "PlatePrev"
	_plate_prev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_plate_prev.stretch_mode = TextureRect.STRETCH_SCALE
	_plate_prev.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate_prev.material = _mat_prev
	_plate_prev.visible = false
	_stage.add_child(_plate_prev)

	_action_prev = Intro2DActionLayer.new()
	_action_prev.name = "ActionPrev"
	_action_prev.visible = false
	_plate_prev.add_child(_action_prev)

	_plate_curr = TextureRect.new()
	_plate_curr.name = "PlateCurr"
	_plate_curr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_plate_curr.stretch_mode = TextureRect.STRETCH_SCALE
	_plate_curr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate_curr.material = _mat_curr
	_stage.add_child(_plate_curr)

	_action_curr = Intro2DActionLayer.new()
	_action_curr.name = "ActionCurr"
	_plate_curr.add_child(_action_curr)

	_flash_rect = ColorRect.new()
	_flash_rect.name = "TransitionFlash"
	_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_flash_rect)

	_particles = Intro2DParticles.new()
	_particles.name = "AtmosphereParticles"
	add_child(_particles)


func _make_plate_material() -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	if _plate_shader != null:
		mat.shader = _plate_shader
	if _grain_tex != null:
		mat.set_shader_parameter("paper_tex", _grain_tex)
	mat.set_shader_parameter("paper_amount", 0.09)
	mat.set_shader_parameter("grain_amount", 0.028)
	mat.set_shader_parameter("wipe_progress", 1.0)
	mat.set_shader_parameter("wipe_mode", 0)
	return mat


func _settings(font: Font, font_size: int, color: Color, outline: int = 0, shadow: bool = true) -> LabelSettings:
	var ls: LabelSettings = LabelSettings.new()
	ls.font = font
	ls.font_size = font_size
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = Color(0.04, 0.03, 0.02, 0.88)
	if shadow:
		ls.shadow_color = Color(0.0, 0.0, 0.0, 0.72)
		ls.shadow_size = 8
		ls.shadow_offset = Vector2(0.0, 2.0)
	return ls


static func _spaced(base: Font, spacing: int) -> FontVariation:
	var fv: FontVariation = FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = spacing
	return fv


func _build_ui() -> void:
	_ui_root = Control.new()
	_ui_root.name = "CinemaOverlayUI"
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ui_root)

	_bar_top = _rect(Color(0.012, 0.010, 0.008, 1.0))
	_bar_bottom = _rect(Color(0.012, 0.010, 0.008, 1.0))

	var gold: Color = Color(0.86, 0.70, 0.40)
	var parchment: Color = Color(0.95, 0.91, 0.82)

	_chapter_box = VBoxContainer.new()
	_chapter_box.add_theme_constant_override("separation", 6)
	_chapter_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_chapter_box)

	_era_label = _label(_settings(_spaced(_font_body, 5), 18, gold, 3), _chapter_box)
	_era_rule = ColorRect.new()
	_era_rule.color = Color(gold.r, gold.g, gold.b, 0.85)
	_era_rule.custom_minimum_size = Vector2(240.0, 2.0)
	_era_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_era_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chapter_box.add_child(_era_rule)
	_place_label = _label(_settings(_spaced(_font_bold, 3), 38, parchment, 6), _chapter_box)
	_sub_label = _label(_settings(_font_body, 17, Color(0.82, 0.76, 0.64), 3), _chapter_box)

	_sub_zh = _label(_settings(_spaced(_font_body, 1), 24, parchment, 0, false), _ui_root)
	_sub_zh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_zh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_en = _label(_settings(_spaced(_font_body, 1), 15, Color(0.78, 0.73, 0.64), 0, false), _ui_root)
	_sub_en.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_en.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.add_theme_constant_override("separation", 10)
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.visible = false
	_ui_root.add_child(_title_box)

	_title_zh = _label(_settings(_spaced(_font_bold, 16), 104, Color(0.93, 0.78, 0.46), 10), _title_box)
	_title_zh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var en_row: HBoxContainer = HBoxContainer.new()
	en_row.alignment = BoxContainer.ALIGNMENT_CENTER
	en_row.add_theme_constant_override("separation", 22)
	en_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.add_child(en_row)

	_title_rule_l = ColorRect.new()
	_title_rule_l.color = Color(gold.r, gold.g, gold.b, 0.82)
	_title_rule_l.custom_minimum_size = Vector2(0.0, 1.5)
	_title_rule_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title_rule_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	en_row.add_child(_title_rule_l)

	_title_en = _label(_settings(_spaced(_font_body, 10), 20, Color(0.86, 0.80, 0.66), 4), en_row)

	_title_rule_r = ColorRect.new()
	_title_rule_r.color = _title_rule_l.color
	_title_rule_r.custom_minimum_size = Vector2(0.0, 1.5)
	_title_rule_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title_rule_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	en_row.add_child(_title_rule_r)

	_fade_rect = ColorRect.new()
	_fade_rect.name = "FadeCurtain"
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.012, 0.010, 0.008, 1.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_fade_rect)

	_skip_label = _label(_settings(_font_body, 13, Color(0.74, 0.68, 0.58), 0, false), _ui_root)
	_skip_label.text = "按住 Esc 跳过序章　·　空格 / 左键  下一幕"
	_skip_bar = _rect(gold)

	var vp_node: Viewport = get_viewport()
	if vp_node != null:
		vp_node.size_changed.connect(_on_viewport_resized)
	_layout_ui()


func _rect(c: Color) -> ColorRect:
	var r: ColorRect = ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(r)
	return r


func _label(ls: LabelSettings, parent: Control) -> Label:
	var l: Label = Label.new()
	l.label_settings = ls
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _on_viewport_resized() -> void:
	_layout_ui()
	var vp: Vector2 = _get_vp_size()
	if _has_active_cut and _cut_index >= 0 and _cut_index < cuts.size():
		_curr_overscan = _compute_shot_overscan(cuts[_cut_index], _curr_tex, vp)
		if _trans_active and not _prev_cut.is_empty():
			_prev_overscan = _compute_shot_overscan(_prev_cut, _prev_tex, vp)


func _layout_ui() -> void:
	if _ui_root == null:
		return
	var vp: Vector2 = _get_vp_size()
	var bar_h: float = vp.y * BAR_RATIO
	_chapter_box.position = Vector2(vp.x * 0.06, bar_h + vp.y * 0.042)
	_chapter_box.size = Vector2(vp.x * 0.62, 0.0)

	var sub_block_h: float = 62.0
	var top_y: float = vp.y - bar_h + maxf(6.0, (bar_h - sub_block_h) * 0.5)
	_sub_zh.position = Vector2(vp.x * 0.06, top_y)
	_sub_zh.size = Vector2(vp.x * 0.88, 34.0)
	_sub_en.position = Vector2(vp.x * 0.06, top_y + 34.0)
	_sub_en.size = Vector2(vp.x * 0.88, 28.0)

	# Upper-middle dark breathing space above the crown-and-sword motif
	_title_box.position = Vector2(0.0, vp.y * 0.145)
	_title_box.size = Vector2(vp.x, vp.y * 0.25)

	_skip_label.reset_size()
	var sk: Vector2 = _skip_label.get_minimum_size()
	_skip_label.position = Vector2(vp.x - sk.x - vp.x * 0.035, maxf(8.0, (bar_h - sk.y) * 0.5))


# =========================================================================
# Multi-Track Audio Engine (BGM + Auto-Ducking, Ambience, VO, SFX Pool)
# =========================================================================

func _build_audio() -> void:
	for i: int in range(2):
		var b: AudioStreamPlayer = AudioStreamPlayer.new()
		b.name = "BgmCh_%d" % i
		b.volume_db = SILENT_DB
		add_child(b)
		_bgm.append(b)
		var a: AudioStreamPlayer = AudioStreamPlayer.new()
		a.name = "AmbCh_%d" % i
		a.volume_db = SILENT_DB
		add_child(a)
		_amb.append(a)
	_vo = AudioStreamPlayer.new()
	_vo.name = "VoPlayer"
	add_child(_vo)
	for i: int in range(8):
		var s: AudioStreamPlayer = AudioStreamPlayer.new()
		s.name = "SfxSlot_%d" % i
		add_child(s)
		_sfx.append(s)


func _stop_all_audio() -> void:
	for p: AudioStreamPlayer in _bgm:
		p.stop()
	for p: AudioStreamPlayer in _amb:
		p.stop()
	for p: AudioStreamPlayer in _sfx:
		p.stop()
	if _vo != null:
		_vo.stop()


func _load_stream(id: String, looped: bool) -> AudioStream:
	if id.is_empty():
		return null
	var key: String = id + ("#loop" if looped else "")
	if _streams.has(key):
		return _streams[key] as AudioStream
	var dirs: Array[String] = [_audio_dir]
	if not dirs.has(CINE_AUDIO_DIR):
		dirs.append(CINE_AUDIO_DIR)
	if not dirs.has(AUDIO_DIR):
		dirs.append(AUDIO_DIR)

	var stream: AudioStream = null
	for dir_path: String in dirs:
		for ext: String in [".mp3", ".ogg", ".wav"]:
			var res_path: String = dir_path + id + ext
			if ResourceLoader.exists(res_path):
				stream = ResourceLoader.load(res_path) as AudioStream
			if stream == null:
				var abs_path: String = ProjectSettings.globalize_path(res_path)
				if FileAccess.file_exists(abs_path):
					if ext == ".mp3":
						stream = AudioStreamMP3.load_from_file(abs_path)
					elif ext == ".ogg":
						stream = AudioStreamOggVorbis.load_from_file(abs_path)
					elif ext == ".wav":
						stream = AudioStreamWAV.load_from_file(abs_path)
			if stream != null:
				break
		if stream != null:
			break

	if stream != null:
		stream = _apply_stream_loop(stream, looped)
	_streams[key] = stream
	return stream


static func _apply_stream_loop(stream: AudioStream, looped: bool) -> AudioStream:
	if stream is AudioStreamMP3:
		var mp3: AudioStreamMP3 = stream as AudioStreamMP3
		if mp3.loop != looped:
			var dup: AudioStreamMP3 = mp3.duplicate() as AudioStreamMP3
			dup.loop = looped
			return dup
	elif stream is AudioStreamOggVorbis:
		var ogg: AudioStreamOggVorbis = stream as AudioStreamOggVorbis
		if ogg.loop != looped:
			var dup2: AudioStreamOggVorbis = ogg.duplicate() as AudioStreamOggVorbis
			dup2.loop = looped
			return dup2
	elif stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		var want_mode: AudioStreamWAV.LoopMode = AudioStreamWAV.LOOP_FORWARD if looped else AudioStreamWAV.LOOP_DISABLED
		if wav.loop_mode != want_mode:
			var dup3: AudioStreamWAV = wav.duplicate() as AudioStreamWAV
			dup3.loop_mode = want_mode
			if looped and dup3.loop_end <= 0 and dup3.mix_rate > 0:
				var len_sec: float = dup3.get_length()
				if len_sec > 0.0:
					dup3.loop_begin = 0
					dup3.loop_end = int(round(len_sec * float(dup3.mix_rate)))
			return dup3
	return stream


func _set_bgm(id: String) -> void:
	if id == _bgm_id:
		return
	_bgm_id = id
	var old_i: int = _bgm_active
	var nxt_i: int = 1 - old_i
	_bgm_target[old_i] = 0.0
	var st: AudioStream = _load_stream(id, true)
	var nxt: AudioStreamPlayer = _bgm[nxt_i]
	if st != null:
		nxt.stream = st
		_bgm_weight[nxt_i] = 0.0
		_bgm_target[nxt_i] = 1.0
		nxt.volume_db = SILENT_DB
		nxt.play()
	else:
		_bgm_weight[nxt_i] = 0.0
		_bgm_target[nxt_i] = 0.0
		nxt.stop()
	_bgm_active = nxt_i


func _set_ambience(id: String) -> void:
	if id == _amb_id:
		return
	_amb_id = id
	var old_i: int = _amb_active
	var nxt_i: int = 1 - old_i
	_amb_target[old_i] = 0.0
	var st: AudioStream = _load_stream(id, true)
	var nxt: AudioStreamPlayer = _amb[nxt_i]
	if st != null:
		nxt.stream = st
		_amb_weight[nxt_i] = 0.0
		_amb_target[nxt_i] = 1.0
		nxt.volume_db = SILENT_DB
		nxt.play()
	else:
		_amb_weight[nxt_i] = 0.0
		_amb_target[nxt_i] = 0.0
		nxt.stop()
	_amb_active = nxt_i


func _update_audio_mix(delta: float) -> void:
	var dt: float = maxf(0.0, delta)
	var vo_active: bool = (_vo != null and _vo.playing)
	var target_duck: float = BGM_DUCK_DB if vo_active else 0.0
	var duck_rate: float = 9.0 if vo_active else 2.8
	_bgm_duck_db = lerpf(_bgm_duck_db, target_duck, clampf(dt * duck_rate, 0.0, 1.0))

	var master_env: float = 1.0
	if _ending:
		master_env = 1.0 - smoothstep(0.0, END_FADE, _end_time)

	for i: int in range(2):
		var bgm_rate: float = 0.55 if _bgm_target[i] > _bgm_weight[i] else 0.65
		_bgm_weight[i] = move_toward(_bgm_weight[i], _bgm_target[i], dt * bgm_rate)
		var eff_b: float = _bgm_weight[i] * master_env
		var bp: AudioStreamPlayer = _bgm[i]
		if eff_b <= 0.001:
			bp.volume_db = SILENT_DB
			if _bgm_target[i] <= 0.001 and bp.playing:
				bp.stop()
		else:
			var ep_b: float = sin(clampf(eff_b, 0.0, 1.0) * PI * 0.5)
			bp.volume_db = BGM_DB + _bgm_duck_db + linear_to_db(maxf(0.0001, ep_b))

		var amb_rate: float = 0.60 if _amb_target[i] > _amb_weight[i] else 0.72
		_amb_weight[i] = move_toward(_amb_weight[i], _amb_target[i], dt * amb_rate)
		var eff_a: float = _amb_weight[i] * master_env
		var ap: AudioStreamPlayer = _amb[i]
		if eff_a <= 0.001:
			ap.volume_db = SILENT_DB
			if _amb_target[i] <= 0.001 and ap.playing:
				ap.stop()
		else:
			var ep_a: float = sin(clampf(eff_a, 0.0, 1.0) * PI * 0.5)
			ap.volume_db = AMB_DB + linear_to_db(maxf(0.0001, ep_a))


func _play_sfx(id: String, db: float) -> void:
	var st: AudioStream = _load_stream(id, false)
	if st == null:
		return
	for p: AudioStreamPlayer in _sfx:
		if not p.playing:
			p.stream = st
			p.volume_db = db
			p.play()
			return
