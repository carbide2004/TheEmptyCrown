class_name ShowcaseDirector
extends Node
## Automated gameplay showcase director (docs/plans/gameplay_showcase_plan.md).
## Plays a playlist of data/showcase.json shots: battle shots run a real, pre-rolled BattleWorld in
## BattleView cinematic mode with a scripted camera and impact slow motion; campaign shots host the real
## campaign map (ShowcaseCampaignShot: fixture world, camera, orders, virtual cursor on HUD anchors);
## title shots show 2D cards.
## Driven frame-by-frame by tools/render_showcase_movie.gd under Movie Maker (--write-movie --fixed-fps).

signal finished

const DATA_PATH: String = "res://data/showcase.json"
const GRADE_SHADER_PATH: String = "res://assets/shaders/cinematic_grade.gdshader"
const GRAIN_TEX_PATH: String = "res://assets/ui/ui_grain.png"
const VALID_KINDS: Array[String] = ["battle", "campaign", "title"]
const DEFAULT_PLAYLIST: String = "full"
const VALID_TRANSITIONS: Array[String] = ["cut", "fade"]
const FADE_SECONDS: float = 0.4
const END_FADE: float = 1.0
## Music changes between shots start this long BEFORE the cut (spanning the black fade) ...
const BGM_LEAD_SECONDS: float = 3.0
## ... as an equal-power crossfade of this length, so the next segment's track is already up at the cut.
const BGM_XFADE_SECONDS: float = 3.2
## Title-card text placeholder replaced by showcase.json "version" (kept equal to the main-menu footer by tests).
const VERSION_TOKEN: String = "{version}"

## Optional single-shot filter (e.g. "S11"); empty = whole playlist.
var shot_filter: String = ""
## Named playlist from showcase.json "playlists" (e.g. "full", "battle").
var playlist: String = DEFAULT_PLAYLIST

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
var _campaign_shot: ShowcaseCampaignShot
## Battle shots with "hud": true run in a separate, non-cinematic BattleView (real tactical HUD, banners,
## selection rings, drag gizmo and RTS camera) driven by ShowcaseBattleControls.
var _hud_view: BattleView
var _controls: ShowcaseBattleControls
var _prev_scale_size: Vector2i = Vector2i.ZERO
## Per-shot extra music gain ("bgm_gain_db"), eased so cuts between shots never jump in level.
var _bgm_gain_db: float = 0.0
## True once this shot's look-ahead (next shot's music / gain) has started.
var _bgm_lead_started: bool = false
## Reel clock (seconds since the first shot began) and the music dips registered on it: each shot's
## "bgm_dips" [{t, db, in, out}] become absolute {at, db, in, out}, so a dip may run on across a cut.
var _reel_time: float = 0.0
var _bgm_dips: Array[Dictionary] = []
## Music gain last sent to BgmManager (eased shot gain + dips).
var _applied_bgm_db: float = 0.0
## Every ShowcaseCampaignShot error (unresolved anchors, failed fixture ops) for the render log.
var campaign_errors: Array[String] = []


static func load_showcase_data() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return parsed as Dictionary if parsed is Dictionary else {}


## Shots of a named playlist in playlist order (all shots in file order when the file has no playlists).
## Unknown ids are skipped; returns [] for an unknown playlist name.
static func resolve_playlist(d: Dictionary, playlist_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var by_id: Dictionary = {}
	for s_var in d.get("shots", []) as Array:
		var s: Dictionary = s_var as Dictionary
		by_id[String(s.get("id", ""))] = s
	var lists: Dictionary = d.get("playlists", {}) as Dictionary
	if lists.is_empty():
		for s_var in d.get("shots", []) as Array:
			out.append(s_var as Dictionary)
		return out
	for id_var in lists.get(playlist_name, []) as Array:
		if by_id.has(String(id_var)):
			out.append(by_id[String(id_var)] as Dictionary)
	return out


## Title card with "{version}" placeholders filled from showcase.json "version".
static func resolve_card(card: Dictionary, d: Dictionary) -> Dictionary:
	var out: Dictionary = card.duplicate()
	var version: String = String(d.get("version", ""))
	for key: String in ["title_zh", "title_en", "subtitle", "footer"]:
		if out.has(key):
			out[key] = String(out[key]).replace(VERSION_TOKEN, version)
	return out


## Summed music dip (dB, <= 0) at reel time `t` for absolute dips {at, db, in, out}: smoothstep down over
## `in` seconds to the peak at `at`, then back up over `out` seconds.
static func bgm_dip_db(dips: Array, t: float) -> float:
	var total: float = 0.0
	for d_var in dips:
		var d: Dictionary = d_var as Dictionary
		var at: float = float(d.get("at", 0.0))
		var t_in: float = maxf(0.01, float(d.get("in", 0.3)))
		var t_out: float = maxf(0.01, float(d.get("out", 2.0)))
		if t < at - t_in or t > at + t_out:
			continue
		var k: float = (t - (at - t_in)) / t_in if t <= at else 1.0 - (t - at) / t_out
		total += float(d.get("db", 0.0)) * smoothstep(0.0, 1.0, k)
	return total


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
	if shot_filter.is_empty():
		shots = resolve_playlist(data, playlist)
	else:
		for s_var in data.get("shots", []) as Array:
			var s: Dictionary = s_var as Dictionary
			if String(s.get("id", "")) == shot_filter:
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
		push_error("ShowcaseDirector: no shots to play (playlist='%s', filter='%s')." % [playlist, shot_filter])
		_finish()
		return
	print("[Showcase] playlist '%s': %d shot(s), %.1fs total" % [playlist if shot_filter.is_empty() else shot_filter, shots.size(), total_duration(shots)])
	# Deferred: campaign shots add their scene to the root, which is still busy adding the director.
	_begin_shot.call_deferred(0)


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
	_bgm_lead_started = false
	var shot: Dictionary = shots[index]
	var kind: String = String(shot.get("kind", "battle"))
	_register_bgm_dips(shot)
	overlay.hide_tag(true)
	_end_campaign_shot()
	_end_hud_battle()
	# Normally already running from the previous shot's look-ahead; this only starts the first track.
	_set_bgm(String(shot.get("bgm", "")), 1.0, float(shot.get("bgm_start_offset", 0.0)))
	if kind == "battle" and bool(shot.get("hud", false)):
		overlay.hide_title()
		_start_hud_battle(shot)
	elif kind == "battle":
		overlay.hide_title()
		_attach_battle_view(true)
		camera.make_current()
		_start_battle(shot)
	elif kind == "campaign":
		overlay.hide_title()
		_prep = null
		view.set_cinematic_active(false)
		# The battle view's WorldEnvironment/sun must not share the 3D world with the campaign map.
		_attach_battle_view(false)
		var fid: String = String(shot.get("fixture", ""))
		_campaign_shot = ShowcaseCampaignShot.begin(get_tree(), shot, _fixtures.get(fid, {}) as Dictionary, view.registry, overlay)
		if _campaign_shot == null:
			push_error("ShowcaseDirector: campaign shot %s failed to start (fixture %s)." % [String(shot.get("id", "")), fid])
	else:
		_prep = null
		view.set_cinematic_active(false)
		overlay.show_title(resolve_card(shot.get("card", {}) as Dictionary, data))
	if _fade_in_for(index) <= 0.0:
		overlay.set_fade(0.0)
	print("[Showcase] shot %s (%s) %.1fs" % [String(shot.get("id", "")), kind, float(shot.get("duration", 0.0))])
	_apply_frame(0.0)


func _attach_battle_view(attached: bool) -> void:
	if attached and view.get_parent() == null:
		add_child(view)
		move_child(view, 0)
	elif not attached and view.get_parent() == self:
		remove_child(view)


## Called by the renderer before it frees the director (also when stopped mid-shot by --max-seconds):
## ends the running shot and frees the cinematic view if a campaign shot had detached it, so nothing
## is orphaned at exit.
func shutdown() -> void:
	_done = true
	_end_campaign_shot()
	_end_hud_battle()
	_attach_battle_view(true)


func _end_campaign_shot() -> void:
	if _campaign_shot == null:
		return
	for e: String in _campaign_shot.errors:
		push_warning("ShowcaseDirector: %s" % e)
	campaign_errors.append_array(_campaign_shot.errors)
	_campaign_shot.end()
	_campaign_shot = null


func _start_hud_battle(shot: Dictionary) -> void:
	view.set_cinematic_active(false)
	_attach_battle_view(false)
	var fid: String = String(shot.get("fixture", ""))
	_prep = ShowcaseBattlePrep.prepare(fid, _fixtures.get(fid, {}) as Dictionary, shot.get("actions", []) as Array,
		float(shot.get("prewarm_seconds", 0.0)), view.registry, true)
	if _prep == null:
		return
	# The game UI is authored for a 1600x900 canvas: render the HUD at that scale (1.2x at 1080p).
	var tree: SceneTree = get_tree()
	_prev_scale_size = tree.root.content_scale_size
	tree.root.content_scale_size = ShowcaseCampaignShot.UI_BASE_SIZE
	overlay.set_canvas_factor(float(tree.root.size.y) / float(ShowcaseCampaignShot.UI_BASE_SIZE.y) if tree.root.size.y > 0 else 1.0)
	_hud_view = BattleView.new()
	_hud_view.name = "ShowcaseHudBattle"
	add_child(_hud_view)
	move_child(_hud_view, 0)
	_hud_view.start_showcase_battle(_prep.world, _prep.terrain_bake)
	# The controls guide card opens by default; keep the frame clear for the demonstration.
	if _hud_view.hud.is_help_open():
		_hud_view.hud.toggle_help()
	_hud_view.rts_camera.camera.make_current()
	_apply_mood(_moods.get(String(shot.get("mood", "")), {}) as Dictionary, _hud_view)
	_controls = ShowcaseBattleControls.new(_hud_view, overlay)
	_controls.begin(shot)


func _end_hud_battle() -> void:
	if _controls != null:
		_controls.end()
		for e: String in _controls.errors:
			push_warning("ShowcaseDirector: %s" % e)
		campaign_errors.append_array(_controls.errors)
		_controls = null
	if _hud_view != null:
		BattleView._stop_audio_recursive(_hud_view)
		remove_child(_hud_view)
		_hud_view.free()
		_hud_view = null
		var tree: SceneTree = get_tree()
		if _prev_scale_size != Vector2i.ZERO:
			tree.root.content_scale_size = _prev_scale_size
		overlay.set_canvas_factor(1.0)
		camera.make_current()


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
	_apply_mood(_moods.get(String(shot.get("mood", "")), {}) as Dictionary, view)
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
	_reel_time += delta
	var dur: float = float(shots[_index].get("duration", 1.0))
	var bgm_lead: float = minf(BGM_LEAD_SECONDS, dur * 0.6)
	var gain_target: float = float(shots[_index].get("bgm_gain_db", 0.0))
	if _index + 1 < shots.size() and _shot_time >= dur - bgm_lead:
		var next_shot: Dictionary = shots[_index + 1]
		gain_target = float(next_shot.get("bgm_gain_db", 0.0))
		if not _bgm_lead_started:
			_bgm_lead_started = true
			# Look-ahead: a new segment's track crossfades in across the cut instead of starting on it.
			var next_ctx: String = String(next_shot.get("bgm", ""))
			if not next_ctx.is_empty() and float(shots[_index].get("bgm_fade_out", 0.0)) <= 0.0:
				_set_bgm(next_ctx, BGM_XFADE_SECONDS, float(next_shot.get("bgm_start_offset", 0.0)))
	_update_bgm_gain(delta, gain_target)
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
	if String(shot.get("kind", "battle")) == "battle" and _controls != null and _hud_view != null:
		_prep.issue_due(t)
		_controls.update(t, delta)
		var hud_spd: float = ShowcaseBattleCamera.speed_at(shot.get("speed", []) as Array, t)
		_hud_view.time_scale = hud_spd
		overlay.set_speed_badge(hud_spd)
	elif String(shot.get("kind", "battle")) == "battle" and _prep != null:
		_prep.issue_due(t)
		cam_rig.update(t, delta)
		var spd: float = ShowcaseBattleCamera.speed_at(shot.get("speed", []) as Array, t)
		view.time_scale *= spd
		overlay.set_speed_badge(spd)
		if cam_rig.slowmo_started_at >= 0.0 and not _logged_slowmo:
			_logged_slowmo = true
			print("[Showcase]   slow-mo at t=%.2fs" % cam_rig.slowmo_started_at)
	elif String(shot.get("kind", "battle")) == "campaign":
		if _campaign_shot != null:
			_campaign_shot.update(t, delta)
		# The badge follows the live map clock: it appears once the shot's time_speed action runs
		# (and while time flows), "badge_speed" only caps which shots may show it.
		var badge: float = 1.0
		if _campaign_shot != null and _campaign_shot.world != null and _campaign_shot.world.is_time_flowing():
			badge = minf(_campaign_shot.world.time_speed, float(shot.get("badge_speed", 1.0)))
		overlay.set_speed_badge(badge, "×%s" % String.num(badge, 1).trim_suffix(".0"))
	else:
		overlay.update_title(t)
		overlay.set_speed_badge(1.0)

	var tag: String = String(shot.get("tag_zh", ""))
	if not tag.is_empty():
		var tag_at: float = float(shot.get("tag_at", 1.0))
		var tag_until: float = float(shot.get("tag_until", dur - 0.8))
		if t >= tag_at and t < tag_until:
			if overlay.get_tag_text() != tag:
				overlay.show_tag(tag, String(shot.get("tag_sub_zh", "")), String(shot.get("tag_pos", "left")))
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
	_end_campaign_shot()
	_end_hud_battle()
	_attach_battle_view(true)
	view.set_cinematic_active(false)
	_set_bgm("")
	finished.emit()


func _update_bgm_gain(delta: float, target_db: float) -> void:
	_bgm_gain_db = move_toward(_bgm_gain_db, target_db, delta * 2.0)
	var total: float = _bgm_gain_db + bgm_dip_db(_bgm_dips, _reel_time)
	if is_equal_approx(total, _applied_bgm_db):
		return
	_applied_bgm_db = total
	var bgm: Node = get_tree().root.get_node_or_null("BgmManager")
	if bgm != null:
		bgm.call("set_showcase_extra_gain_db", total)


## Short music dips (e.g. softening a loud downbeat that lands right after a quiet bar).
func _register_bgm_dips(shot: Dictionary) -> void:
	for i in range(_bgm_dips.size() - 1, -1, -1):
		var old: Dictionary = _bgm_dips[i]
		if float(old.get("at", 0.0)) + float(old.get("out", 0.0)) < _reel_time:
			_bgm_dips.remove_at(i)
	for d_var in shot.get("bgm_dips", []) as Array:
		var d: Dictionary = d_var as Dictionary
		_bgm_dips.append({"at": _reel_time + float(d.get("t", 0.0)), "db": float(d.get("db", 0.0)),
			"in": float(d.get("in", 0.3)), "out": float(d.get("out", 2.0))})


func _set_bgm(context_id: String, fade_sec: float = 1.0, start_offset: float = 0.0) -> void:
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
		bgm.call("play_context", context_id, fade_sec, start_offset)


# =========================================================================
# Mood / lighting (ported from the legacy prologue presets)
# =========================================================================

static func _col(m: Dictionary, key: String, fallback: Color) -> Color:
	return Color.from_string(String(m.get(key, "")), fallback)


func _apply_mood(m: Dictionary, target: BattleView) -> void:
	if m.is_empty():
		return
	var env: Environment = target.get_world_environment()
	var sky: ProceduralSkyMaterial = target.get_sky_material()
	var sun: DirectionalLight3D = target.get_sun_light()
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
