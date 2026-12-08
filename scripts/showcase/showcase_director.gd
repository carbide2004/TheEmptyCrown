class_name ShowcaseDirector
extends Node
## Automated gameplay showcase director (docs/plans/gameplay_showcase_plan.md).
## Plays the shot list in data/showcase.json: battle shots run a real, pre-rolled BattleWorld in
## BattleView cinematic mode with a scripted camera and impact slow motion; title shots show 2D cards.
## Driven frame-by-frame by tools/render_showcase_movie.gd under Movie Maker (--write-movie --fixed-fps).

signal finished

const DATA_PATH: String = "res://data/showcase.json"
const GRADE_SHADER_PATH: String = "res://assets/shaders/cinematic_grade.gdshader"
const GRAIN_TEX_PATH: String = "res://assets/ui/ui_grain.png"
const VALID_KINDS: Array[String] = ["battle", "title"]
const VALID_TRANSITIONS: Array[String] = ["cut", "fade"]
const FADE_SECONDS: float = 0.4
const END_FADE: float = 1.0

## Optional single-shot filter (e.g. "S11"); empty = whole reel.
var shot_filter: String = ""

var data: Dictionary = {}
var shots: Array[Dictionary] = []
var view: BattleView
var camera: Camera3D
var overlay: ShowcaseOverlay
var cam_rig: ShowcaseBattleCamera

var _moods: Dictionary = {}
var _fixtures: Dictionary = {}
var _grade_mat: ShaderMaterial
var _index: int = -1
var _shot_time: float = 0.0
var _prep: ShowcaseBattlePrep
var _bgm_context: String = ""
var _done: bool = false
var _logged_slowmo: bool = false


static func load_showcase_data() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return parsed as Dictionary if parsed is Dictionary else {}


static func total_duration(shot_list: Array) -> float:
	var total: float = 0.0
	for s_var in shot_list:
		total += float((s_var as Dictionary).get("duration", 0.0))
	return total


func _ready() -> void:
	GameSession.showcase_mode = true
	data = load_showcase_data()
	_moods = data.get("moods", {}) as Dictionary
	_fixtures = data.get("fixtures", {}) as Dictionary
	for s_var in data.get("shots", []) as Array:
		var s: Dictionary = s_var as Dictionary
		if shot_filter.is_empty() or String(s.get("id", "")) == shot_filter:
			shots.append(s)

	view = BattleView.new()
	view.name = "ShowcaseBattle"
	view.cinematic_mode = true
	add_child(view)
	view.set_cinematic_active(false)

	camera = Camera3D.new()
	camera.name = "ShowcaseCamera"
	camera.near = 0.1
	camera.far = 1500.0
	add_child(camera)
	camera.make_current()
	cam_rig = ShowcaseBattleCamera.new(camera, view)

	_build_grade()
	overlay = ShowcaseOverlay.new()
	overlay.name = "ShowcaseOverlay"
	add_child(overlay)
	overlay.set_fade(1.0)

	if shots.is_empty():
		push_error("ShowcaseDirector: no shots to play (filter='%s')." % shot_filter)
		_finish()
		return
	print("[Showcase] %d shot(s), %.1fs total" % [shots.size(), total_duration(shots)])
	_begin_shot(0)


func _build_grade() -> void:
	var grade_layer: CanvasLayer = CanvasLayer.new()
	grade_layer.name = "GradeLayer"
	grade_layer.layer = 20
	add_child(grade_layer)
	var grade: ColorRect = ColorRect.new()
	grade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grade_mat = ShaderMaterial.new()
	_grade_mat.shader = load(GRADE_SHADER_PATH) as Shader
	_grade_mat.set_shader_parameter("paper_tex", ViewAssetUtils.load_texture(GRAIN_TEX_PATH))
	_grade_mat.set_shader_parameter("paper", 0.08)
	_grade_mat.set_shader_parameter("gamma", 1.04)
	_grade_mat.set_shader_parameter("vignette", 0.62)
	_grade_mat.set_shader_parameter("grain", 0.02)
	grade.material = _grade_mat
	grade_layer.add_child(grade)


func is_finished() -> bool:
	return _done


func current_shot_id() -> String:
	if _index < 0 or _index >= shots.size():
		return ""
	return String(shots[_index].get("id", ""))


# =========================================================================
# Shot lifecycle
# =========================================================================

func _begin_shot(index: int) -> void:
	_index = index
	_shot_time = 0.0
	_logged_slowmo = false
	var shot: Dictionary = shots[index]
	var kind: String = String(shot.get("kind", "battle"))
	overlay.hide_tag(true)
	_set_bgm(String(shot.get("bgm", "")))
	if kind == "battle":
		overlay.hide_title()
		_start_battle(shot)
	else:
		_prep = null
		view.set_cinematic_active(false)
		overlay.show_title(shot.get("card", {}) as Dictionary)
	if _fade_in_for(index) <= 0.0:
		overlay.set_fade(0.0)
	print("[Showcase] shot %s (%s) %.1fs" % [String(shot.get("id", "")), kind, float(shot.get("duration", 0.0))])
	_apply_frame(0.0)


func _start_battle(shot: Dictionary) -> void:
	var fid: String = String(shot.get("fixture", ""))
	var fixture: Dictionary = _fixtures.get(fid, {}) as Dictionary
	_prep = ShowcaseBattlePrep.prepare(fid, fixture, shot.get("actions", []) as Array,
		float(shot.get("prewarm_seconds", 0.0)), view.registry, true)
	if _prep == null:
		view.set_cinematic_active(false)
		return
	view.start_cinematic_battle(_prep.world, _prep.terrain_bake)
	view.set_cinematic_active(true)
	view.set_hud_visible(bool(shot.get("hud", false)))
	_apply_mood(_moods.get(String(shot.get("mood", "")), {}) as Dictionary)
	cam_rig.begin(shot)
	view.sync_cinematic_soldiers()


func _fade_in_for(index: int) -> float:
	if index == 0:
		return FADE_SECONDS
	var shot: Dictionary = shots[index]
	return FADE_SECONDS if String(shot.get("transition", "cut")) == "fade" else 0.0


func _fade_out_for(index: int) -> float:
	if index + 1 >= shots.size():
		return END_FADE
	var next_shot: Dictionary = shots[index + 1]
	return FADE_SECONDS if String(next_shot.get("transition", "cut")) == "fade" else 0.0


func _process(delta: float) -> void:
	if _done or _index < 0:
		return
	_shot_time += delta
	var dur: float = float(shots[_index].get("duration", 1.0))
	# Optional music tail: fade the running track out over the last `bgm_fade_out` seconds of a shot
	# (the outro keeps the battle theme instead of cutting to a new, quiet-intro track).
	var bgm_tail: float = float(shots[_index].get("bgm_fade_out", 0.0))
	if bgm_tail > 0.0 and not _bgm_context.is_empty() and _shot_time >= dur - bgm_tail:
		_bgm_context = ""
		var bgm: Node = get_tree().root.get_node_or_null("BgmManager")
		if bgm != null:
			bgm.call("stop_bgm", maxf(0.1, dur - _shot_time))
	if _shot_time >= dur:
		if _index + 1 >= shots.size():
			_finish()
			return
		_begin_shot(_index + 1)
		return
	_apply_frame(delta)


func _apply_frame(delta: float) -> void:
	var shot: Dictionary = shots[_index]
	var dur: float = float(shot.get("duration", 1.0))
	var t: float = _shot_time
	if String(shot.get("kind", "battle")) == "battle" and _prep != null:
		_prep.issue_due(t)
		cam_rig.update(t, delta)
		var spd: float = ShowcaseBattleCamera.speed_at(shot.get("speed", []) as Array, t)
		view.time_scale *= spd
		overlay.set_speed_badge(spd)
		if cam_rig.slowmo_started_at >= 0.0 and not _logged_slowmo:
			_logged_slowmo = true
			print("[Showcase]   slow-mo at t=%.2fs" % cam_rig.slowmo_started_at)
	else:
		overlay.update_title(t)
		overlay.set_speed_badge(1.0)

	var tag: String = String(shot.get("tag_zh", ""))
	if not tag.is_empty():
		var tag_at: float = float(shot.get("tag_at", 1.0))
		var tag_until: float = float(shot.get("tag_until", dur - 0.8))
		if t >= tag_at and t < tag_until:
			if overlay.get_tag_text() != tag:
				overlay.show_tag(tag, String(shot.get("tag_sub_zh", "")))
		elif overlay.get_tag_text() != "":
			overlay.hide_tag()

	var fade_in: float = _fade_in_for(_index)
	var fade_out: float = _fade_out_for(_index)
	var a: float = 0.0
	if fade_in > 0.0:
		a = maxf(a, 1.0 - clampf(t / fade_in, 0.0, 1.0))
	if fade_out > 0.0:
		a = maxf(a, clampf((t - (dur - fade_out)) / fade_out, 0.0, 1.0))
	overlay.set_fade(a)
	overlay.update_overlay(delta)
	if _grade_mat != null:
		# Film grain re-seeds at ~12 Hz (not every frame) so the H.264 encode stays a sane bitrate.
		_grade_mat.set_shader_parameter("time_seed", float(floori(float(Engine.get_process_frames()) / 5.0) % 1000))


func _finish() -> void:
	if _done:
		return
	_done = true
	overlay.set_fade(1.0)
	overlay.hide_tag(true)
	overlay.set_speed_badge(1.0)
	view.set_cinematic_active(false)
	_set_bgm("")
	finished.emit()


func _set_bgm(context_id: String) -> void:
	if context_id == _bgm_context:
		return
	_bgm_context = context_id
	var tree: SceneTree = get_tree()
	var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
	if bgm == null:
		return
	if context_id.is_empty():
		bgm.call("stop_bgm", 0.8)
	else:
		bgm.call("play_context", context_id, 1.0)


# =========================================================================
# Mood / lighting (ported from the legacy prologue presets)
# =========================================================================

static func _col(m: Dictionary, key: String, fallback: Color) -> Color:
	return Color.from_string(String(m.get(key, "")), fallback)


func _apply_mood(m: Dictionary) -> void:
	if m.is_empty():
		return
	var env: Environment = view.get_world_environment()
	var sky: ProceduralSkyMaterial = view.get_sky_material()
	var sun: DirectionalLight3D = view.get_sun_light()
	if env == null:
		return
	var white: Color = Color.WHITE
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if m.has("ambient_color"):
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = _col(m, "ambient_color", white)
	var top: Color = _col(m, "sky_top", Color(0.4, 0.55, 0.7))
	var hor: Color = _col(m, "sky_horizon", Color(0.8, 0.75, 0.65))
	if sky != null:
		sky.sky_top_color = top
		sky.sky_horizon_color = hor
		sky.ground_horizon_color = hor.darkened(0.45)
		sky.ground_bottom_color = top.darkened(0.7)
	env.ambient_light_energy = float(m.get("ambient", 0.7))
	env.fog_enabled = float(m.get("fog_density", 0.0)) > 0.0
	env.fog_light_color = _col(m, "fog_color", white)
	env.fog_density = float(m.get("fog_density", 0.003))
	env.fog_sky_affect = 0.45
	env.volumetric_fog_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = float(m.get("exposure", 1.0))
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.adjustment_enabled = true
	env.adjustment_saturation = float(m.get("saturation", 1.0))
	env.adjustment_contrast = float(m.get("contrast", 1.1))
	env.adjustment_brightness = 0.98
	env.ssao_enabled = true
	env.ssao_intensity = 1.6
	if sun != null:
		sun.light_color = _col(m, "sun_color", white)
		sun.light_energy = float(m.get("sun_energy", 1.5))
		var r: Array = m.get("sun_rot", [-35.0, -40.0]) as Array
		sun.rotation_degrees = Vector3(float(r[0]), float(r[1]), 0.0)
	if _grade_mat != null:
		_grade_mat.set_shader_parameter("tint", _col(m, "tint", white))
		_grade_mat.set_shader_parameter("tint_amount", float(m.get("tint_amount", 0.0)))
