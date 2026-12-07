class_name CampaignIntroView
extends Node3D
## Campaign prologue cinematic ("序章 · 空冕"), played before a new campaign.
## Shots are data-driven (data/campaign_intro.json). Battle shots stage real BattleWorld simulations through
## BattleView's cinematic mode (AI or scripted orders, pre-roll, slow motion on cavalry impact); ceremonial and
## night shots use procedural sets from CinematicSets (coronation dais, moonlit throne hall with the empty crown).
## Narration: English VO from ElevenLabs (tools/generate_intro_audio.py) with Chinese + English subtitles.
## Controls: Space / Enter / left click = next shot; hold Esc = skip.

signal finished

const DATA_PATH: String = "res://data/campaign_intro.json"
const CAMPAIGN_SCENE_PATH: String = "res://scenes/campaign.tscn"
const MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"
const FONT_BODY_PATH: String = "res://assets/fonts/NotoSerifSC-SemiBold.ttf"
const GRADE_SHADER_PATH: String = "res://assets/shaders/cinematic_grade.gdshader"
const GRAIN_TEX_PATH: String = "res://assets/ui/ui_grain.png"
const CINE_AUDIO_DIR: String = "res://assets/audio/cinematic/"
const AUDIO_DIR: String = "res://assets/audio/"
const HALL_BANNERS: Array[String] = ["aurelia", "frostmarch", "greystone", "valgard", "ashland", "solari", "aurelia", "frostmarch", "greystone", "valgard"]

const SHOT_FADE: float = 0.9
const CUT_FADE: float = 0.22
const END_FADE: float = 1.0
const SKIP_HOLD_SECONDS: float = 0.9
const BAR_RATIO: float = 0.12
const BED_DB: float = -13.0
const AMB_DB: float = -14.0
const VO_DB: float = 1.0

## When false (headless tests) the view only emits `finished` instead of changing scene.
var change_scene_on_finish: bool = true

var campaign: CampaignWorld
var view: BattleView
var camera: Camera3D
var cuts: Array[Dictionary] = []

var _data: Dictionary = {}
var _moods: Dictionary = {}
var _is_replay: bool = false
var _registry: DataRegistry
var _cps: float = 9.0
var _line_gap: float = 0.7

var _cut_index: int = 0
var _cut_time: float = 0.0
var _clock: float = 0.0
var _skip_hold: float = 0.0
var _ending: bool = false
var _end_time: float = 0.0
var _done: bool = false
var _booting_cut0: bool = false
var _preparation: CutPreparation
var _prepare_thread: Thread
var _prepare_index: int = -1

# 3D
var _cam_attr: CameraAttributesPractical
var _hall: Node3D
var _shot_root: Node3D
var _set_crown: Node3D
var _flicker_lights: Array[OmniLight3D] = []
var _focus: Vector3 = Vector3.ZERO
var _focus_ready: bool = false
var _pending_orders: Array[Dictionary] = []
var _impacts_seen: int = 0
var _slowmo_t: float = -1.0
var _slowmo_used: bool = false

# UI
var _grade_mat: ShaderMaterial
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

# Audio
var _bed: Array[AudioStreamPlayer] = []
var _bed_active: int = 0
var _bed_id: String = "#"
var _amb: Array[AudioStreamPlayer] = []
var _amb_active: int = 0
var _amb_id: String = "#"
var _vo: AudioStreamPlayer
var _sfx: Array[AudioStreamPlayer] = []
var _sfx_fired: Dictionary = {}
var _vo_fired: Dictionary = {}
var _streams: Dictionary = {}
var _audio_tweens: Dictionary = {} # AudioStreamPlayer -> Tween


## Owns the next cut's simulation and CPU-side terrain until the main thread joins.
## The registry is read-only here; no scene nodes or GPU resources are touched.
class CutPreparation extends RefCounted:
	var setup: BattleSetup
	var registry: DataRegistry
	var orders: Array[Dictionary] = []
	var prewarm_seconds: float
	var world: BattleWorld
	var terrain_bake: TerrainMeshView.TerrainBake
	var _cancelled: bool = false
	var _mutex: Mutex = Mutex.new()

	func prepare() -> void:
		if is_cancelled():
			return
		world = BattleWorld.new()
		if not world.initialize(setup, registry, true):
			world = null
			return
		orders = issue_due_orders(world, orders, 0.0)
		preroll(world, prewarm_seconds, is_cancelled)
		if not is_cancelled():
			terrain_bake = TerrainMeshView.bake_terrain(world.terrain)

	func cancel() -> void:
		_mutex.lock()
		_cancelled = true
		_mutex.unlock()

	func is_cancelled() -> bool:
		_mutex.lock()
		var cancelled: bool = _cancelled
		_mutex.unlock()
		return cancelled

	static func preroll(battle: BattleWorld, seconds: float, cancelled: Callable = Callable()) -> void:
		for i in range(int(seconds / BattleView.FIXED_SIM_DT)):
			if i % 4 == 0 and cancelled.is_valid() and bool(cancelled.call()):
				break
			battle.step(BattleView.FIXED_SIM_DT)
			battle.clear_visual_events()
			if battle.battle_over:
				break

	static func issue_due_orders(battle: BattleWorld, pending: Array[Dictionary], now: float) -> Array[Dictionary]:
		var keep: Array[Dictionary] = []
		for order in pending:
			if float(order.get("at", 0.0)) > now:
				keep.append(order)
				continue
			var si: int = int(order.get("squad", 0))
			var ti: int = int(order.get("attack", -1))
			if si >= 0 and si < battle.squads.size() and ti >= 0 and ti < battle.squads.size():
				battle.squads[si].issue_attack(battle.squads[ti].id, bool(order.get("charge", false)))
		return keep


func _ready() -> void:
	var tree: SceneTree = get_tree()
	var bgm: Node = tree.root.get_node_or_null("BgmManager") if (tree != null and tree.root != null) else null
	if bgm != null:
		bgm.call("stop_bgm", 0.6)
	_is_replay = GameSession.intro_replay or not (GameSession.active_campaign is CampaignWorld)
	if not _is_replay:
		campaign = GameSession.active_campaign as CampaignWorld
	_data = load_intro_data()
	_moods = _data.get("moods", {}) as Dictionary
	_cps = float(_data.get("chars_per_second", 9.0))
	_line_gap = float(_data.get("line_gap", 0.7))
	_font_bold = UITheme.font_bold()
	_font_body = load(FONT_BODY_PATH) as Font
	if _font_body == null:
		_font_body = _font_bold

	view = BattleView.new()
	view.name = "CinematicBattle"
	view.cinematic_mode = true
	add_child(view)
	_registry = view.registry
	view.set_cinematic_active(false)

	_cam_attr = CameraAttributesPractical.new()
	_cam_attr.dof_blur_far_enabled = true
	_cam_attr.dof_blur_amount = 0.05
	camera = Camera3D.new()
	camera.name = "CinematicCamera"
	camera.near = 0.1
	camera.far = 1500.0
	camera.attributes = _cam_attr
	add_child(camera)
	camera.make_current()

	_shot_root = Node3D.new()
	_shot_root.name = "ShotProps"
	add_child(_shot_root)

	_build_ui()
	_build_audio()
	cuts = build_cuts()
	if cuts.is_empty():
		_finish_now()
		return
	var cut0_kind: String = String(cuts[0].get("type", "battle"))
	if DisplayServer.get_name() != "headless" and cut0_kind != "hall" and cut0_kind != "title":
		# Keep black curtain seamless from Main Menu while Cut 0 simulates & bakes terrain off the main thread.
		_fade_rect.color.a = 1.0
		_booting_cut0 = true
		_queue_cut_preparation(0)
	else:
		_begin_cut(0)
		_apply_frame(0.0)


func _ensure_hall() -> Node3D:
	if _hall == null:
		_hall = CinematicSets.build_throne_hall(HALL_BANNERS)
		_hall.visible = false
		add_child(_hall)
	return _hall


func _exit_tree() -> void:
	_cancel_preparation()
	_kill_all_audio_tweens()
	CinematicSets.clear_cache()


static func load_intro_data() -> Dictionary:
	var f: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("CampaignIntroView: cannot open %s" % DATA_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("CampaignIntroView: invalid JSON in %s" % DATA_PATH)
		return {}
	return parsed as Dictionary


# =========================================================================
# Timeline
# =========================================================================

func build_cuts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var player: CampaignParty = campaign.player if campaign != null else null
	var company: String = player.name_zh if player != null else ""
	var town: String = _nearest_town_name(player.pos) if player != null else ""
	for shot_var in _data.get("shots", []) as Array:
		var shot: Dictionary = shot_var as Dictionary
		var kind: String = String(shot.get("type", "battle"))
		if kind == "company" and _is_replay:
			continue
		if kind == "montage":
			_append_montage(shot, out)
			continue
		var cut: Dictionary = shot.duplicate(true)
		cut["type"] = kind
		cut["place"] = String(shot.get("place", "")).replace("{company}", company).replace("{town}", town)
		var zh: Array = []
		for l_var in shot.get("lines", []) as Array:
			zh.append(String(l_var).replace("{company}", company).replace("{town}", town))
		var vo_ids: Array = []
		for i in range((shot.get("lines_en", []) as Array).size()):
			vo_ids.append("vo_%s_%d" % [String(shot.get("id", "")), i])
		cut["schedule"] = _schedule(zh, shot.get("lines_en", []) as Array, vo_ids, float(shot.get("line_start", 1.0)))
		cut["duration"] = maxf(float(shot.get("min_duration", 10.0)), _schedule_end(cut["schedule"] as Array) + 1.6)
		cut["fade_in"] = SHOT_FADE
		cut["fade_out"] = SHOT_FADE
		if kind == "company" and player != null:
			var fdef: Dictionary = _registry.get_faction(player.faction_id)
			cut["sub"] = "自%s · %s启程" % [String(fdef.get("name_zh", "")), town]
		out.append(cut)
	if not out.is_empty():
		out[0]["fade_in"] = 1.8
		out[out.size() - 1]["fade_out"] = 0.0
	return out


func _append_montage(shot: Dictionary, out: Array[Dictionary]) -> void:
	var entries: Array = shot.get("cuts", []) as Array
	for i in range(entries.size()):
		var e: Dictionary = entries[i] as Dictionary
		var fid: String = String(e.get("faction", ""))
		var fdef: Dictionary = _registry.get_faction(fid)
		if fdef.is_empty():
			continue
		var zh: Array = []
		var en: Array = []
		var vo: Array = []
		if i == 0:
			for l_var in shot.get("lines", []) as Array:
				zh.append(String(l_var))
			var en_src: Array = shot.get("lines_en", []) as Array
			for k in range(en_src.size()):
				en.append(String(en_src[k]))
				vo.append("vo_%s_%d" % [String(shot.get("id", "")), k])
		zh.append("「%s」" % String(fdef.get("motto_zh", "")))
		en.append(String(e.get("line_en", "")))
		vo.append("vo_%s_%s" % [String(shot.get("id", "")), fid])
		var sched: Array = _schedule(zh, en, vo, 0.5)
		var lean: float = 12.0 if i % 2 == 0 else -12.0
		var cut: Dictionary = {
			"id": "%s_%s" % [String(shot.get("id", "montage")), fid],
			"type": "montage",
			"duration": maxf(float(shot.get("per_cut", 4.6)), _schedule_end(sched) + 0.7),
			"mood": String(e.get("mood", "temperate_day")),
			"era": String(shot.get("era", "")),
			"place": String(fdef.get("name_zh", "")),
			"sub": String(fdef.get("ruler_zh", "")),
			"schedule": sched,
			"battle": {"seed": int(e.get("seed", 61210 + i)), "biome": String(e.get("biome", "temperate")), "ruggedness": 0.3, "forest": 0.4,
				"factions": [fid, String(e.get("enemy", "outlaws"))], "team0_ai": 3, "team1_ai": 3, "prewarm": 3.0},
			"cam": {"target": "team0", "from": {"dist": 24.0, "yaw": 180.0 + lean, "pitch": 9.0, "lift": 1.4, "dz": -3.0, "fov": 34.0},
				"to": {"dist": 20.0, "yaw": 180.0 - lean * 0.5, "pitch": 8.0, "lift": 1.4, "dz": -3.0, "fov": 36.0}},
			"bed": String(shot.get("bed", "")),
			"ambience": String(shot.get("ambience", "")),
			"fade_in": SHOT_FADE if i == 0 else CUT_FADE,
			"fade_out": CUT_FADE if i < entries.size() - 1 else SHOT_FADE,
		}
		out.append(cut)


## Lays out subtitle/VO lines back to back: each line lasts as long as its voice-over (or a reading-time estimate).
func _schedule(zh: Array, en: Array, vo_ids: Array, start: float) -> Array:
	var out: Array = []
	var t: float = start
	for i in range(maxi(zh.size(), en.size())):
		var z: String = String(zh[i]) if i < zh.size() else ""
		var e: String = String(en[i]) if i < en.size() else ""
		var vid: String = String(vo_ids[i]) if i < vo_ids.size() else ""
		var vo_len: float = 0.0
		var st: AudioStream = _load_stream(vid, false) if not vid.is_empty() else null
		if st != null:
			vo_len = st.get_length()
		var dur: float = maxf(maxf(vo_len, float(z.length()) / _cps), 2.4)
		out.append({"zh": z, "en": e, "vo": vid if st != null else "", "start": t, "dur": dur})
		t += dur + _line_gap
	return out


static func _schedule_end(sched: Array) -> float:
	if sched.is_empty():
		return 0.0
	var last: Dictionary = sched[sched.size() - 1] as Dictionary
	return float(last["start"]) + float(last["dur"])


func _nearest_town_name(pos: Vector2) -> String:
	var best: String = ""
	var best_d: float = INF
	for s in campaign.settlements:
		if s.kind == "town" and s.pos.distance_squared_to(pos) < best_d:
			best_d = s.pos.distance_squared_to(pos)
			best = s.name_zh
	return best


# =========================================================================
# Shot setup
# =========================================================================

func _begin_cut(index: int) -> void:
	_cut_index = index
	_cut_time = 0.0
	_sfx_fired.clear()
	_vo_fired.clear()
	_vo.stop()
	for p in _sfx:
		p.stop()
	_focus_ready = false
	_pending_orders.clear()
	_slowmo_t = -1.0
	_slowmo_used = false
	for ch in _shot_root.get_children():
		_shot_root.remove_child(ch)
		ch.queue_free()
	_set_crown = null
	_flicker_lights.clear()

	var cut: Dictionary = cuts[index]
	var kind: String = String(cut.get("type", "battle"))
	var is_hall: bool = kind == "hall" or kind == "title"
	if is_hall:
		var hall: Node3D = _ensure_hall()
		hall.visible = true
		view.set_cinematic_active(false)
		_collect_flicker(hall)
	else:
		if _hall != null:
			_hall.visible = false
		_start_battle_for(cut, _take_preparation(index))
	_queue_next_battle(index)
	_apply_mood(_mood(String(cut.get("mood", "temperate_day"))), is_hall)
	_set_bed(String(cut.get("bed", "")))
	_set_ambience(String(cut.get("ambience", "")))

	_era_label.text = String(cut.get("era", ""))
	_place_label.text = String(cut.get("place", ""))
	_sub_label.text = String(cut.get("sub", ""))
	_sub_label.visible = not _sub_label.text.is_empty()
	_chapter_box.visible = kind != "title"
	_title_box.visible = kind == "title"
	if kind == "title":
		_title_zh.text = String(cut.get("title_zh", "空  冕"))
		_title_en.text = String(cut.get("title_en", "THE EMPTY CROWN"))
	_sub_zh.text = ""
	_sub_en.text = ""


func _start_battle_for(cut: Dictionary, prep: CutPreparation) -> void:
	if prep == null or prep.world == null:
		view.set_cinematic_active(false)
		return
	var b: Dictionary = cut.get("battle", {}) as Dictionary
	view.start_cinematic_battle(prep.world, prep.terrain_bake)
	view.set_cinematic_active(true)
	_pending_orders = prep.orders
	view.paused = bool(b.get("paused", false))
	_impacts_seen = view.cinematic_impacts
	if String(cut.get("set", "")) == "coronation":
		var sp: Array = cut.get("set_pos", [0.0, 0.0]) as Array
		var x: float = float(sp[0])
		var z: float = float(sp[1])
		var set_root: Node3D = CinematicSets.build_coronation_set(cut.get("set_banners", []) as Array)
		set_root.position = Vector3(x, view.world.terrain.get_height(x, z) - 0.05, z)
		_shot_root.add_child(set_root)
		_set_crown = set_root.get_meta("crown") as Node3D
	for f_var in cut.get("fires", []) as Array:
		var f: Array = f_var as Array
		var fire: Node3D = CinematicSets.make_fire(float(f[2]), true, 2.2 + float(f[2]) * 0.8)
		var fx: float = float(f[0])
		var fz: float = float(f[1])
		fire.position = Vector3(fx, view.world.terrain.get_height(fx, fz) + float(f[3]), fz)
		_shot_root.add_child(fire)
	_collect_flicker(_shot_root)


func _make_preparation(index: int) -> CutPreparation:
	var cut: Dictionary = cuts[index]
	var b: Dictionary = cut.get("battle", {}) as Dictionary
	var setup: BattleSetup = _make_setup(cut, b)
	if setup == null:
		return null
	var prep: CutPreparation = CutPreparation.new()
	prep.setup = setup
	prep.registry = _registry
	prep.prewarm_seconds = float(b.get("prewarm", 0.0))
	for order in b.get("orders", []) as Array:
		prep.orders.append((order as Dictionary).duplicate())
	return prep


func _queue_cut_preparation(index: int) -> void:
	if index < 0 or index >= cuts.size():
		return
	if _prepare_index == index:
		return
	_cancel_preparation()
	var prep: CutPreparation = _make_preparation(index)
	if prep != null:
		var worker: Thread = Thread.new()
		if worker.start(prep.prepare) == OK:
			_preparation = prep
			_prepare_thread = worker
			_prepare_index = index


func _queue_next_battle(index: int) -> void:
	for i in range(index + 1, cuts.size()):
		var kind: String = String(cuts[i].get("type", "battle"))
		if kind == "hall" or kind == "title":
			continue
		_queue_cut_preparation(i)
		return
	_cancel_preparation()


func _take_preparation(index: int) -> CutPreparation:
	if _prepare_index == index:
		_prepare_thread.wait_to_finish()
		var prep: CutPreparation = _preparation
		_clear_preparation()
		return prep
	_cancel_preparation()
	var prep: CutPreparation = _make_preparation(index)
	if prep != null:
		prep.prepare()
	return prep


func _cancel_preparation() -> void:
	if _prepare_thread == null:
		return
	_preparation.cancel()
	_prepare_thread.wait_to_finish()
	_clear_preparation()


func _clear_preparation() -> void:
	_preparation = null
	_prepare_thread = null
	_prepare_index = -1


func _make_setup(cut: Dictionary, b: Dictionary) -> BattleSetup:
	var seed_v: int = int(b.get("seed", 61200))
	var siege: bool = bool(b.get("siege", false))
	var params: BattleSceneParams = BattleSceneParams.create_siege_default(seed_v) if siege else BattleSceneParams.create_field_default(seed_v)
	params.seed = seed_v
	var kind: String = String(cut.get("type", "battle"))
	var biome: String = String(b.get("biome", ""))
	var factions: Array = b.get("factions", ["aurelia", "greystone"]) as Array
	var player: CampaignParty = campaign.player if kind == "company" and campaign != null else null
	if player != null:
		factions = [player.faction_id, "outlaws"]
		biome = _faction_biome(player.faction_id)
	params.biome = biome if not biome.is_empty() else "temperate"
	params.ruggedness = float(b.get("ruggedness", params.ruggedness))
	params.forest_density = float(b.get("forest", params.forest_density))
	params.has_river = bool(b.get("river", false))
	params.siege_tier = int(b.get("siege_tier", params.siege_tier))
	params.team0_ai_tier = int(b.get("team0_ai", 3))
	params.team1_ai_tier = int(b.get("team1_ai", 3))
	var f0: String = String(factions[0])
	var f1: String = String(factions[1])

	if b.has("squads"):
		var setup: BattleSetup = BattleSetup.new()
		setup.terrain_seed = seed_v
		setup.scene_params = params
		setup.team_factions = {0: f0, 1: f1}
		for s_var in b.get("squads", []) as Array:
			var s: Dictionary = s_var as Dictionary
			var facing: Vector2 = Vector2(float(s.get("fx", 0.0)), float(s.get("fz", -1.0))).normalized()
			setup.add_squad(int(s.get("team", 0)), String(s.get("unit", "")), int(s.get("count", 16)),
				Vector2(float(s.get("x", 0.0)), float(s.get("z", 0.0))), facing, bool(s.get("cmd", false)))
		return setup

	var r0: Array[Dictionary] = _roster_from(b.get("roster0", []) as Array)
	var r1: Array[Dictionary] = _roster_from(b.get("roster1", []) as Array)
	if player != null:
		r0.clear()
		for st_var in player.troops:
			var st: Dictionary = st_var as Dictionary
			r0.append({"unit_id": String(st.get("unit_id", "")), "count": maxi(6, int(st.get("count", 6))), "is_commander": r0.is_empty()})
		r1 = _roster_from([["outlaw_looter", 8, true]])
	if r0.is_empty():
		r0 = BattleSetup.create_default_faction_roster(_registry, f0, siege)
	if r1.is_empty():
		r1 = BattleSetup.create_default_faction_roster(_registry, f1, siege)
	return BattleSetup.create_custom_battle(_registry, params, f0, r0, f1, r1)


static func _roster_from(spec: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e_var in spec:
		var e: Array = e_var as Array
		out.append({"unit_id": String(e[0]), "count": int(e[1]), "is_commander": bool(e[2]) if e.size() > 2 else false})
	return out


static func _faction_biome(fid: String) -> String:
	match fid:
		"frostmarch", "valgard":
			return "snow"
		"greystone":
			return "highland"
		"ashland":
			return "steppe"
		"solari":
			return "desert"
	return "temperate"


func _issue_due_orders(now: float) -> void:
	if not _pending_orders.is_empty() and view.world != null:
		_pending_orders = CutPreparation.issue_due_orders(view.world, _pending_orders, now)


func _collect_flicker(n: Node) -> void:
	for ch in n.get_children():
		if ch is OmniLight3D and ch.has_meta("flicker"):
			_flicker_lights.append(ch as OmniLight3D)
		_collect_flicker(ch)


# =========================================================================
# Main loop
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
	if _booting_cut0:
		if _prepare_thread != null and _prepare_thread.is_alive():
			return
		_booting_cut0 = false
		_begin_cut(0)
		_apply_frame(0.0)
		return
	advance_time(delta, true)


func _unhandled_input(event: InputEvent) -> void:
	if _done or _ending or _booting_cut0:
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
	if cuts.is_empty() or _ending:
		return
	var cut: Dictionary = cuts[_cut_index]
	var dur: float = float(cut.get("duration", 1.0))
	var fo: float = maxf(float(cut.get("fade_out", SHOT_FADE)), 0.35)
	if _cut_index == cuts.size() - 1:
		_start_ending()
	elif _cut_time < dur - fo:
		var sched: Array = cut.get("schedule", []) as Array
		for i in range(sched.size()):
			_vo_fired[i] = true
		var sfx_list: Array = cut.get("sfx", []) as Array
		for i in range(sfx_list.size()):
			_sfx_fired[i] = true
		_cut_time = dur - fo
		_vo.stop()
		for p in _sfx:
			p.stop()


func skip_all() -> void:
	_start_ending()


## Jumps to `time` seconds into cut `index`, simulating the battle up to that moment (stills / previews).
func seek(index: int, time: float) -> void:
	if cuts.is_empty():
		return
	_ending = false
	_begin_cut(clampi(index, 0, cuts.size() - 1))
	_issue_due_orders(time)
	if view.world != null and view.visible and not view.paused and time > 0.0:
		CutPreparation.preroll(view.world, time)
	_cut_time = maxf(0.0, time)
	var sched: Array = cuts[_cut_index].get("schedule", []) as Array
	for i in range(sched.size()):
		if float((sched[i] as Dictionary)["start"]) <= time:
			_vo_fired[i] = true
	_apply_frame(0.0)


func advance_time(delta: float, keep_responsive: bool = false) -> void:
	if _done:
		return
	_clock += delta
	if _ending:
		_end_time += delta
		_apply_frame(delta)
		if _end_time >= END_FADE:
			_finish_now()
		return
	_cut_time += delta
	var duration: float = float(cuts[_cut_index].get("duration", 1.0))
	if _cut_time >= duration:
		if _cut_index + 1 >= cuts.size():
			_start_ending()
			_apply_frame(delta)
			return
		if keep_responsive and _prepare_index == _cut_index + 1 and _prepare_thread.is_alive():
			# A rapid skip can get here before pre-roll completes. Hold on black and keep input live.
			_cut_time = duration
			view.set_process(false)
			_vo.stop()
			_update_overlay(cuts[_cut_index], delta)
			return
		_begin_cut(_cut_index + 1)
	_apply_frame(delta)


func current_cut_index() -> int:
	return _cut_index


func is_finished() -> bool:
	return _done


func _start_ending() -> void:
	if not _ending:
		_ending = true
		_end_time = 0.0
		_kill_all_audio_tweens()
		if _vo != null:
			_vo.stop()
		for p in _sfx:
			p.stop()


func _finish_now() -> void:
	if _done:
		return
	_done = true
	_cancel_preparation()
	for p in _bed:
		p.stop()
	for p in _amb:
		p.stop()
	for p in _sfx:
		p.stop()
	if _vo != null:
		_vo.stop()
	GameSession.intro_replay = false
	finished.emit()
	if not change_scene_on_finish or not is_inside_tree():
		return
	if _is_replay:
		get_tree().change_scene_to_file(MENU_SCENE_PATH)
	else:
		GameSession.has_saved_camera = false
		get_tree().change_scene_to_file(CAMPAIGN_SCENE_PATH)


func _apply_frame(delta: float) -> void:
	var cut: Dictionary = cuts[_cut_index]
	var dur: float = maxf(0.01, float(cut.get("duration", 1.0)))
	var t: float = clampf(_cut_time / dur, 0.0, 1.0)
	if view.visible and view.world != null:
		_issue_due_orders(_cut_time)
		_update_slowmo(cut, delta)
	_update_camera(cut, t, delta)
	if view.visible and view.world != null and (_cut_time == 0.0 or delta == 0.0):
		view.sync_cinematic_soldiers()
	for i in range(_flicker_lights.size()):
		var l: OmniLight3D = _flicker_lights[i]
		if is_instance_valid(l):
			var base: float = float(l.get_meta("flicker"))
			l.light_energy = base * (0.85 + 0.12 * sin(_clock * 13.0 + float(i) * 2.1) + 0.08 * sin(_clock * 29.0 + float(i)))
	_update_text(cut)
	_update_audio_cues(cut)
	_update_overlay(cut, delta)


func _update_slowmo(cut: Dictionary, delta: float) -> void:
	var sm: Dictionary = cut.get("slowmo", {}) as Dictionary
	if sm.is_empty():
		view.time_scale = 1.0
		return
	if not _slowmo_used and view.cinematic_impacts > _impacts_seen:
		_slowmo_used = true
		_slowmo_t = 0.0
		for s_var in cut.get("impact_sfx", []) as Array:
			var s: Dictionary = s_var as Dictionary
			_play_sfx(String(s.get("id", "")), float(s.get("db", -6.0)))
	if _slowmo_t >= 0.0:
		_slowmo_t += delta
		var hold: float = float(sm.get("hold", 2.0))
		var scale_v: float = float(sm.get("scale", 0.3))
		if _slowmo_t < hold:
			view.time_scale = scale_v
		else:
			view.time_scale = lerpf(scale_v, 1.0, clampf((_slowmo_t - hold) / 0.9, 0.0, 1.0))
	else:
		view.time_scale = 1.0


# =========================================================================
# Camera
# =========================================================================

static func _ease(t: float) -> float:
	return lerpf(t, 0.5 - 0.5 * cos(PI * t), 0.72)


func _resolve_target(target: String, cam: Dictionary) -> Vector3:
	var w: BattleWorld = view.world
	if target == "set:crown" and _set_crown != null:
		return _set_crown.global_position
	if target == "point":
		var p: Array = cam.get("point", [0.0, 0.0, 0.0]) as Array
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	if w == null:
		return _focus
	var acc: Vector2 = Vector2.ZERO
	var n: int = 0
	if target.begins_with("squad:"):
		var idx: int = int(target.substr(6))
		if idx >= 0 and idx < w.squads.size():
			acc = w.squads[idx].get_centroid()
			n = 1
	elif target == "team0" or target == "team1":
		var team: int = 0 if target == "team0" else 1
		for sq in w.squads:
			if sq.team == team and sq.get_fighting_count() > 0:
				acc += sq.get_centroid()
				n += 1
	else: # contact: midpoint of the closest pair of opposing squads
		var best: float = INF
		for a in w.squads:
			if a.team != 0 or a.get_fighting_count() == 0:
				continue
			for b in w.squads:
				if b.team != 1 or b.get_fighting_count() == 0:
					continue
				var d: float = a.get_centroid().distance_squared_to(b.get_centroid())
				if d < best:
					best = d
					acc = (a.get_centroid() + b.get_centroid()) * 0.5
					n = 1
	if n == 0:
		return _focus
	var xz: Vector2 = acc / float(n)
	return Vector3(xz.x, w.terrain.get_height(xz.x, xz.y), xz.y)


func _hall_point(v: Variant) -> Vector3:
	var hall: Node3D = _ensure_hall()
	if typeof(v) == TYPE_STRING and String(v) == "hall:crown":
		return (hall.get_meta("crown") as Node3D).global_position + Vector3(0.0, 0.12, 0.0)
	var a: Array = v as Array
	return hall.global_transform * Vector3(float(a[0]), float(a[1]), float(a[2]))


func _update_camera(cut: Dictionary, t: float, delta: float) -> void:
	var cam: Dictionary = cut.get("cam", {}) as Dictionary
	var e: float = _ease(t)
	if cam.has("dolly"):
		var d: Dictionary = cam["dolly"] as Dictionary
		var pos: Vector3 = _hall_point(d.get("from_pos")).lerp(_hall_point(d.get("to_pos")), e)
		var look: Vector3 = _hall_point(d.get("from_look")).lerp(_hall_point(d.get("to_look")), e)
		camera.fov = lerpf(float(d.get("fov_from", 42.0)), float(d.get("fov_to", 42.0)), e)
		camera.global_position = pos
		camera.look_at(look, Vector3.UP)
		_set_dof(pos.distance_to(look), 0.6)
		_sync_battle_camera()
		return
	var cf: Dictionary = cam.get("from", {}) as Dictionary
	var ct: Dictionary = cam.get("to", cf) as Dictionary
	var target: Vector3 = _resolve_target(String(cam.get("target", "contact")), cam)
	if not _focus_ready:
		_focus = target
		_focus_ready = true
	else:
		_focus = _focus.lerp(target, 1.0 - exp(-2.6 * maxf(delta, 0.0)))
	var dist: float = lerpf(float(cf.get("dist", 20.0)), float(ct.get("dist", 20.0)), e)
	var yaw: float = deg_to_rad(lerpf(float(cf.get("yaw", 0.0)), float(ct.get("yaw", 0.0)), e))
	var pitch: float = deg_to_rad(lerpf(float(cf.get("pitch", 10.0)), float(ct.get("pitch", 10.0)), e))
	var lift: float = lerpf(float(cf.get("lift", 0.0)), float(ct.get("lift", 0.0)), e)
	var off: Vector3 = Vector3(lerpf(float(cf.get("dx", 0.0)), float(ct.get("dx", 0.0)), e), lift, lerpf(float(cf.get("dz", 0.0)), float(ct.get("dz", 0.0)), e))
	var focus: Vector3 = _focus + off
	var horiz: float = cos(pitch) * dist
	var pos2: Vector3 = focus + Vector3(sin(yaw) * horiz, sin(pitch) * dist, cos(yaw) * horiz)
	if view.world != null and view.visible:
		pos2.y = maxf(pos2.y, view.world.terrain.get_height(pos2.x, pos2.z) + 1.1)
	camera.fov = lerpf(float(cf.get("fov", 42.0)), float(ct.get("fov", 42.0)), e)
	camera.global_position = pos2
	camera.look_at(focus, Vector3.UP)
	_set_dof(pos2.distance_to(focus), 1.0)
	_sync_battle_camera()


func _set_dof(focal: float, strength: float) -> void:
	_cam_attr.dof_blur_far_distance = focal * 1.9
	_cam_attr.dof_blur_far_transition = focal * 2.2
	_cam_attr.dof_blur_amount = 0.045 * strength


func _sync_battle_camera() -> void:
	# Soldier sprites billboard toward the RTS rig camera: keep it glued to the cinematic camera.
	if view != null and view.rts_camera != null and view.rts_camera.camera != null:
		view.rts_camera.camera.global_transform = camera.global_transform


# =========================================================================
# Mood / lighting
# =========================================================================

func _mood(id: String) -> Dictionary:
	return _moods.get(id, _moods.get("temperate_day", {})) as Dictionary


static func _col(m: Dictionary, key: String, fallback: Color) -> Color:
	return Color.from_string(String(m.get(key, "")), fallback)


func _apply_mood(m: Dictionary, interior: bool) -> void:
	var env: Environment = view.get_world_environment()
	var sky: ProceduralSkyMaterial = view.get_sky_material()
	var sun: DirectionalLight3D = view.get_sun_light()
	if env == null:
		return
	var white: Color = Color.WHITE
	if String(m.get("bg", "sky")) == "black" or interior:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.0, 0.0, 0.0)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = _col(m, "ambient_color", Color(0.16, 0.18, 0.26))
	else:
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
	var vol: float = float(m.get("vol_fog", 0.0))
	env.volumetric_fog_enabled = vol > 0.0
	env.volumetric_fog_density = vol
	env.volumetric_fog_albedo = _col(m, "vol_fog_albedo", white)
	env.volumetric_fog_length = 90.0
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_temporal_reprojection_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = float(m.get("exposure", 1.0))
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.adjustment_enabled = true
	env.adjustment_saturation = float(m.get("saturation", 1.0))
	env.adjustment_contrast = float(m.get("contrast", 1.1))
	env.adjustment_brightness = 0.97
	env.ssao_enabled = not interior
	env.ssao_intensity = 1.6
	if sun != null:
		sun.light_color = _col(m, "sun_color", white)
		sun.light_energy = float(m.get("sun_energy", 1.5))
		var r: Array = m.get("sun_rot", [-35.0, -40.0]) as Array
		sun.rotation_degrees = Vector3(float(r[0]), float(r[1]), 0.0)
		sun.light_volumetric_fog_energy = 1.4
	_grade_mat.set_shader_parameter("tint", _col(m, "tint", white))
	_grade_mat.set_shader_parameter("tint_amount", float(m.get("tint_amount", 0.0)))


# =========================================================================
# Text, audio cues, overlay
# =========================================================================

func _update_text(cut: Dictionary) -> void:
	var dur: float = float(cut.get("duration", 1.0))
	var tt: float = _cut_time
	var kind: String = String(cut.get("type", "battle"))
	var out_a: float = 1.0 - smoothstep(dur - 0.9, dur - 0.2, tt)
	var hs: float = 0.2 if kind == "montage" else 0.7
	var head_a: float = smoothstep(hs, hs + 0.9, tt) * out_a
	_era_label.modulate.a = head_a
	_era_rule.modulate.a = head_a
	_era_rule.custom_minimum_size.x = 240.0 * smoothstep(hs, hs + 1.5, tt)
	_place_label.modulate.a = smoothstep(hs + 0.3, hs + 1.2, tt) * out_a
	_sub_label.modulate.a = smoothstep(hs + 0.6, hs + 1.5, tt) * out_a * 0.9

	var sched: Array = cut.get("schedule", []) as Array
	var shown: bool = false
	for i in range(sched.size()):
		var ln: Dictionary = sched[i] as Dictionary
		var st: float = float(ln["start"])
		var en: float = st + float(ln["dur"])
		if tt >= st - 0.05 and tt < en + 0.45:
			_sub_zh.text = String(ln["zh"])
			_sub_en.text = String(ln["en"])
			var a: float = smoothstep(st - 0.05, st + 0.3, tt) * (1.0 - smoothstep(en + 0.05, en + 0.45, tt))
			_sub_zh.modulate.a = a
			_sub_en.modulate.a = a * 0.8
			shown = true
			break
	if not shown:
		_sub_zh.modulate.a = 0.0
		_sub_en.modulate.a = 0.0

	if kind == "title":
		var fade_out: float = 1.0 - smoothstep(dur - 1.2, dur - 0.2, tt)
		_title_zh.modulate.a = smoothstep(1.0, 3.2, tt) * fade_out
		var ea: float = smoothstep(2.2, 4.0, tt) * fade_out
		_title_en.modulate.a = ea
		var rw: float = 280.0 * smoothstep(2.0, 4.6, tt)
		_title_rule_l.custom_minimum_size.x = rw
		_title_rule_r.custom_minimum_size.x = rw
		_title_rule_l.modulate.a = ea
		_title_rule_r.modulate.a = ea


func _update_audio_cues(cut: Dictionary) -> void:
	var sched: Array = cut.get("schedule", []) as Array
	for i in range(sched.size()):
		if _vo_fired.has(i):
			continue
		var ln: Dictionary = sched[i] as Dictionary
		if _cut_time >= float(ln["start"]):
			_vo_fired[i] = true
			var vid: String = String(ln.get("vo", ""))
			if not vid.is_empty():
				_vo.stream = _load_stream(vid, false)
				_vo.volume_db = VO_DB
				_vo.play()
	var list: Array = cut.get("sfx", []) as Array
	for i in range(list.size()):
		if _sfx_fired.has(i):
			continue
		var s: Dictionary = list[i] as Dictionary
		if _cut_time >= float(s.get("at", 0.0)):
			_sfx_fired[i] = true
			_play_sfx(String(s.get("id", "")), float(s.get("db", -10.0)))


func _update_overlay(cut: Dictionary, delta: float) -> void:
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var bar_h: float = vp.y * BAR_RATIO
	var bar_in: float = smoothstep(0.0, 1.8, _elapsed_before(_cut_index) + _cut_time)
	_bar_top.size = Vector2(vp.x, bar_h * bar_in)
	_bar_bottom.size = Vector2(vp.x, bar_h * bar_in)
	_bar_bottom.position = Vector2(0.0, vp.y - bar_h * bar_in)
	var dur: float = float(cut.get("duration", 1.0))
	var fi: float = float(cut.get("fade_in", SHOT_FADE))
	var fo: float = float(cut.get("fade_out", SHOT_FADE))
	var black: float = 0.0
	if fi > 0.0:
		black = maxf(black, 1.0 - smoothstep(0.0, fi, _cut_time))
	if fo > 0.0:
		black = maxf(black, smoothstep(dur - fo, dur, _cut_time))
	if _ending:
		black = maxf(black, smoothstep(0.0, END_FADE, _end_time))
		for p in _bed:
			p.volume_db = lerpf(p.volume_db, -60.0, minf(1.0, delta * 3.0))
		for p in _amb:
			p.volume_db = lerpf(p.volume_db, -60.0, minf(1.0, delta * 3.0))
	_fade_rect.color = Color(0.0, 0.0, 0.0, black)
	_grade_mat.set_shader_parameter("time_seed", fmod(_clock, 10.0))
	_grade_mat.set_shader_parameter("aspect", Vector2(vp.x / maxf(1.0, vp.y), 1.0))
	var hold: float = clampf(_skip_hold / SKIP_HOLD_SECONDS, 0.0, 1.0)
	_skip_label.modulate.a = lerpf(0.4, 0.95, hold) * bar_in
	_skip_bar.size = Vector2(_skip_label.size.x * hold, 2.0)
	_skip_bar.position = _skip_label.position + Vector2(0.0, _skip_label.size.y + 2.0)


func _elapsed_before(index: int) -> float:
	var acc: float = 0.0
	for i in range(mini(index, cuts.size())):
		acc += float(cuts[i].get("duration", 1.0))
	return acc


# =========================================================================
# UI construction
# =========================================================================

func _settings(font: Font, size: int, color: Color, outline: int = 0, shadow: bool = true) -> LabelSettings:
	var ls: LabelSettings = LabelSettings.new()
	ls.font = font
	ls.font_size = size
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = Color(0.04, 0.03, 0.02, 0.85)
	if shadow:
		ls.shadow_color = Color(0.0, 0.0, 0.0, 0.7)
		ls.shadow_size = 8
		ls.shadow_offset = Vector2(0.0, 2.0)
	return ls


static func _spaced(base: Font, spacing: int) -> FontVariation:
	var fv: FontVariation = FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = spacing
	return fv


func _build_ui() -> void:
	var grade_layer: CanvasLayer = CanvasLayer.new()
	grade_layer.layer = 20
	add_child(grade_layer)
	var grade: ColorRect = ColorRect.new()
	grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grade_mat = ShaderMaterial.new()
	_grade_mat.shader = load(GRADE_SHADER_PATH) as Shader
	_grade_mat.set_shader_parameter("paper_tex", ViewAssetUtils.load_texture(GRAIN_TEX_PATH))
	_grade_mat.set_shader_parameter("paper", 0.10)
	_grade_mat.set_shader_parameter("gamma", 1.06)
	_grade_mat.set_shader_parameter("vignette", 0.72)
	grade.material = _grade_mat
	grade_layer.add_child(grade)

	var ui_layer: CanvasLayer = CanvasLayer.new()
	ui_layer.layer = 21
	add_child(ui_layer)
	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(_ui_root)
	_bar_top = _rect(Color(0.012, 0.01, 0.008))
	_bar_bottom = _rect(Color(0.012, 0.01, 0.008))

	var gold: Color = Color(0.86, 0.70, 0.40)
	var parchment: Color = Color(0.95, 0.91, 0.82)
	_chapter_box = VBoxContainer.new()
	_chapter_box.add_theme_constant_override("separation", 6)
	_chapter_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_chapter_box)
	_era_label = _label(_settings(_spaced(_font_body, 5), 19, gold), _chapter_box)
	_era_rule = ColorRect.new()
	_era_rule.color = Color(gold.r, gold.g, gold.b, 0.85)
	_era_rule.custom_minimum_size = Vector2(240.0, 2.0)
	_era_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_chapter_box.add_child(_era_rule)
	_place_label = _label(_settings(_spaced(_font_bold, 3), 40, parchment, 6), _chapter_box)
	_sub_label = _label(_settings(_font_body, 17, Color(0.80, 0.74, 0.62)), _chapter_box)

	_sub_zh = _label(_settings(_spaced(_font_body, 1), 25, parchment, 0, false), _ui_root)
	_sub_zh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_zh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub_en = _label(_settings(_spaced(_font_body, 1), 16, Color(0.78, 0.73, 0.64), 0, false), _ui_root)
	_sub_en.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_en.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.add_theme_constant_override("separation", 10)
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.visible = false
	_ui_root.add_child(_title_box)
	_title_zh = _label(_settings(_spaced(_font_bold, 18), 112, Color(0.93, 0.78, 0.46), 10), _title_box)
	_title_zh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var en_row: HBoxContainer = HBoxContainer.new()
	en_row.alignment = BoxContainer.ALIGNMENT_CENTER
	en_row.add_theme_constant_override("separation", 22)
	_title_box.add_child(en_row)
	_title_rule_l = ColorRect.new()
	_title_rule_l.color = Color(gold.r, gold.g, gold.b, 0.8)
	_title_rule_l.custom_minimum_size = Vector2(0.0, 1.5)
	_title_rule_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	en_row.add_child(_title_rule_l)
	_title_en = _label(_settings(_spaced(_font_body, 11), 21, Color(0.86, 0.80, 0.66)), en_row)
	_title_rule_r = ColorRect.new()
	_title_rule_r.color = _title_rule_l.color
	_title_rule_r.custom_minimum_size = Vector2(0.0, 1.5)
	_title_rule_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	en_row.add_child(_title_rule_r)

	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_fade_rect)
	_skip_label = _label(_settings(_font_body, 13, Color(0.72, 0.66, 0.56), 0, false), _ui_root)
	_skip_label.text = "按住 Esc 跳过序章　·　空格 / 左键  下一幕"
	_skip_bar = _rect(gold)
	get_viewport().size_changed.connect(_layout_ui)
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


func _layout_ui() -> void:
	if _ui_root == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var bar_h: float = vp.y * BAR_RATIO
	_chapter_box.position = Vector2(vp.x * 0.065, bar_h + vp.y * 0.045)
	_chapter_box.size = Vector2(vp.x * 0.6, 0.0)
	var top_y: float = vp.y - bar_h + (bar_h - 62.0) * 0.5
	_sub_zh.position = Vector2(vp.x * 0.06, top_y)
	_sub_zh.size = Vector2(vp.x * 0.88, 34.0)
	_sub_en.position = Vector2(vp.x * 0.06, top_y + 36.0)
	_sub_en.size = Vector2(vp.x * 0.88, 24.0)
	_title_box.position = Vector2(0.0, vp.y * 0.15)
	_title_box.size = Vector2(vp.x, vp.y * 0.26)
	_skip_label.reset_size()
	var sk: Vector2 = _skip_label.get_minimum_size()
	_skip_label.position = Vector2(vp.x - sk.x - vp.x * 0.035, (bar_h - sk.y) * 0.5)


# =========================================================================
# Audio
# =========================================================================

func _build_audio() -> void:
	for i in range(2):
		var b: AudioStreamPlayer = AudioStreamPlayer.new()
		b.volume_db = -60.0
		add_child(b)
		_bed.append(b)
		var a: AudioStreamPlayer = AudioStreamPlayer.new()
		a.volume_db = -60.0
		add_child(a)
		_amb.append(a)
	_vo = AudioStreamPlayer.new()
	add_child(_vo)
	for i in range(8):
		var s: AudioStreamPlayer = AudioStreamPlayer.new()
		add_child(s)
		_sfx.append(s)


func _load_stream(id: String, looped: bool) -> AudioStream:
	if id.is_empty():
		return null
	var key: String = id + ("#loop" if looped else "")
	if _streams.has(key):
		return _streams[key] as AudioStream
	var stream: AudioStream = null
	for dir in [CINE_AUDIO_DIR, AUDIO_DIR]:
		for ext in [".mp3", ".wav", ".ogg"]:
			var path: String = String(dir) + id + String(ext)
			if ResourceLoader.exists(path):
				stream = load(path) as AudioStream
				break
		if stream != null:
			break
	if stream is AudioStreamMP3 and (stream as AudioStreamMP3).loop != looped:
		var mp3: AudioStreamMP3 = (stream as AudioStreamMP3).duplicate() as AudioStreamMP3
		mp3.loop = looped
		stream = mp3
	_streams[key] = stream
	return stream


func _kill_audio_tween(p: AudioStreamPlayer) -> void:
	if _audio_tweens.has(p):
		var old_tw: Tween = _audio_tweens[p] as Tween
		if old_tw != null and old_tw.is_valid():
			old_tw.kill()
		_audio_tweens.erase(p)


func _kill_all_audio_tweens() -> void:
	for k in _audio_tweens.keys():
		var tw: Tween = _audio_tweens[k] as Tween
		if tw != null and tw.is_valid():
			tw.kill()
	_audio_tweens.clear()


func _crossfade(players: Array[AudioStreamPlayer], active: int, id: String, target_db: float) -> int:
	var old: AudioStreamPlayer = players[active]
	var nxt_i: int = 1 - active
	var nxt: AudioStreamPlayer = players[nxt_i]
	_kill_audio_tween(old)
	_kill_audio_tween(nxt)
	if is_inside_tree():
		var tw: Tween = create_tween()
		tw.tween_property(old, "volume_db", -60.0, 1.8)
		tw.tween_callback(old.stop)
		_audio_tweens[old] = tw
	else:
		old.stop()
	var st: AudioStream = _load_stream(id, true)
	if st != null:
		nxt.stream = st
		nxt.volume_db = -40.0
		nxt.play()
		if is_inside_tree():
			var tw2: Tween = create_tween()
			tw2.tween_property(nxt, "volume_db", target_db, 2.2)
			_audio_tweens[nxt] = tw2
		else:
			nxt.volume_db = target_db
	else:
		nxt.stop()
	return nxt_i


func _set_bed(id: String) -> void:
	if id != _bed_id:
		_bed_id = id
		_bed_active = _crossfade(_bed, _bed_active, id, BED_DB)


func _set_ambience(id: String) -> void:
	if id != _amb_id:
		_amb_id = id
		_amb_active = _crossfade(_amb, _amb_active, id, AMB_DB)


func _play_sfx(id: String, db: float) -> void:
	var st: AudioStream = _load_stream(id, false)
	if st == null:
		return
	for p in _sfx:
		if not p.playing:
			p.stream = st
			p.volume_db = db
			p.play()
			return
