class_name TutorialDirector
extends Node3D
## View-layer director for the staged battle tutorial (data/tutorial_battle.json).
## Watches GameSession.tutorial and, per battle step:
##   * advances the pure TutorialBattleScenario (staged mode only),
##   * steers the camera once when the step starts,
##   * paints ground guides (ghost formation on high ground, flank route) with GroundMarkerKit,
##   * highlights the HUD controls the step is about,
##   * shows the step's short callout.
## Camera, ground guides, and HUD stay here; all staged combat rules live in the sim class.

signal squad_spawned(squad: SquadSim)
signal camera_repositioned()

const GHOST_REFRESH_SEC: float = 0.4
const HIGH_GROUND_ZONE_RADIUS: float = 7.0

var _scenario: TutorialBattleScenario = TutorialBattleScenario.new()
var _world: BattleWorld = null
var _hud: BattleHUD = null
var _cam: RTSCamera = null
var _cfg: Dictionary = {}
var _staged: bool = false

var _entered_step: int = -1
var _ghost_mi: MeshInstance3D
var _ghost_label: Label3D
var _ghost_cfg: Dictionary = {}
var _ghost_center: Vector2 = Vector2.INF
var _ghost_reached: bool = false
var _mat_ghost_slot: StandardMaterial3D
var _mat_ghost_ring: StandardMaterial3D
var _mat_ghost_route: StandardMaterial3D
var _ghost_timer: float = 0.0
var _highlight_keys: Array[String] = []


func _ready() -> void:
	_scenario.squad_spawned.connect(squad_spawned.emit)
	_mat_ghost_slot = GroundMarkerKit.make_material(GroundMarkerKit.TEX_BLOB, Color(0.95, 0.88, 0.66, 0.55), 1)
	_mat_ghost_ring = GroundMarkerKit.make_material(GroundMarkerKit.TEX_STROKE, Color(0.95, 0.86, 0.60, 0.8), 1)
	_mat_ghost_route = GroundMarkerKit.make_material(GroundMarkerKit.TEX_CHEVRON, GroundMarkerKit.COLOR_ATTACK, 1)
	_ghost_mi = GroundMarkerKit.make_instance(self, "TutorialGhost")
	_ghost_label = Label3D.new()
	_ghost_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_ghost_label.no_depth_test = true
	_ghost_label.font_size = 40
	_ghost_label.outline_size = 10
	_ghost_label.pixel_size = 0.014
	_ghost_label.modulate = Color(0.98, 0.90, 0.66)
	_ghost_label.outline_modulate = Color(0.06, 0.04, 0.03, 0.95)
	_ghost_label.render_priority = 4
	_ghost_label.outline_render_priority = 3
	_ghost_label.visible = false
	add_child(_ghost_label)


## Call after every battle (re)start. staged = this is the standalone tutorial skirmish whose
## enemies arrive step by step; otherwise only guides/highlights/callouts are shown.
func begin(_view: Node, world: BattleWorld, hud: BattleHUD, cam: RTSCamera, staged: bool) -> void:
	# Keep the existing begin signature for scene/test callers; reactions use typed signals.
	_world = world
	_hud = hud
	_cam = cam
	_staged = staged
	_cfg = BattleSetup.load_tutorial_battle_config()
	_entered_step = -1
	_clear_ghost()
	_scenario.begin(world, _cfg, staged)


func _process(delta: float) -> void:
	if _world == null or _hud == null:
		return
	if _hud.is_pre_battle_open():
		return
	var ts: TutorialState = GameSession.tutorial
	var on: bool = ts.active and ts.track == "battle"
	if not on:
		if _entered_step != -1 or not _highlight_keys.is_empty():
			_entered_step = -1
			_set_highlights([])
			_clear_ghost()
		_scenario.close()
		_scenario.step(delta)
		return

	var idx: int = ts.step_index
	if idx != _entered_step:
		_scenario.advance_to_step(idx)
		_enter_step(idx)
		_entered_step = idx

	var sid: String = ts.get_current_step_id()
	if ts.is_current_step_completed():
		_scenario.complete_step(sid)

	_scenario.step(delta)
	_tick_ghost(delta)


static func get_steps() -> Array[Dictionary]:
	return TutorialState.get_battle_steps()


func _step_cfg(step_id: String) -> Dictionary:
	return (_cfg.get("steps", {}) as Dictionary).get(step_id, {}) as Dictionary


# ---------------------------------------------------------------- stage flow

func _enter_step(idx: int) -> void:
	var steps: Array[Dictionary] = get_steps()
	if idx < 0 or idx >= steps.size():
		return
	var sid: String = String(steps[idx].get("id", ""))
	var sc: Dictionary = _step_cfg(sid)
	if _staged:
		_setup_ghost(sc.get("ghost", {}) as Dictionary)
		_apply_camera(sc.get("camera", {}) as Dictionary)
	else:
		_clear_ghost()
	var keys: Array[String] = []
	for k in sc.get("highlight", []) as Array:
		keys.append(String(k))
	_set_highlights(keys)
	# Callouts narrate the staged scenario, so they only make sense in the tutorial skirmish.
	var callout: String = String(sc.get("callout", ""))
	if _staged and not callout.is_empty():
		_hud.show_callout(callout, UITheme.GOLD, 7.0)


func _player_squad_by_role(role: String) -> SquadSim:
	for sq in _world.squads:
		if sq.team == 0 and sq.get_fighting_count() > 0 and String(sq.unit_def.get("role", "")) == role:
			return sq
	return null


# ---------------------------------------------------------------- camera & highlights

func _own_army_center() -> Vector2:
	var sum: Vector2 = Vector2.ZERO
	var n: int = 0
	for sq in _world.squads:
		if sq.team == 0 and sq.get_fighting_count() > 0:
			sum += sq.get_centroid()
			n += 1
	return sum / float(n) if n > 0 else Vector2(0.0, 30.0)


func _apply_camera(cam_cfg: Dictionary) -> void:
	if _cam == null or cam_cfg.is_empty():
		return
	var focus: String = String(cam_cfg.get("focus", "own_army"))
	var own: Vector2 = _own_army_center()
	var anchor_sq: SquadSim = _player_squad_by_role(String(cam_cfg.get("anchor_role", "")))
	if anchor_sq != null:
		own = anchor_sq.get_centroid()
	var p: Vector2 = own
	var dist: float = float(cam_cfg.get("distance", -1.0))
	if focus == "ghost" and _ghost_center != Vector2.INF:
		p = own.lerp(_ghost_center, 0.5)
	elif focus.begins_with("between:"):
		var other: SquadSim = _scenario.get_named_squad(focus.substr(8))
		if other != null:
			# The view sees further ahead of the focus than behind it, so bias toward our army.
			p = own.lerp(other.get_centroid(), 0.36)
			if dist < 0.0:
				dist = own.distance_to(other.get_centroid()) * 1.5
	_cam.focus_on(p)
	if dist > 0.0:
		_cam.target_distance = clampf(dist, RTSCamera.MIN_DISTANCE, RTSCamera.MAX_DISTANCE)
	# Scripted camera moves must not count as the player's own camera practice (step 1).
	camera_repositioned.emit()


func _set_highlights(keys: Array[String]) -> void:
	_highlight_keys = keys
	_refresh_highlights()


func _refresh_highlights() -> void:
	var resolved: Array[String] = []
	for k in _highlight_keys:
		if k.begins_with("card_role:"):
			var sq: SquadSim = _player_squad_by_role(k.substr(10))
			if sq != null:
				resolved.append("card:%d" % sq.id)
		else:
			resolved.append(k)
	_hud.set_tutorial_highlights(resolved)


# ---------------------------------------------------------------- ground guides

func _clear_ghost() -> void:
	_ghost_cfg = {}
	_ghost_center = Vector2.INF
	_ghost_reached = false
	if _ghost_mi != null:
		(_ghost_mi.mesh as ImmediateMesh).clear_surfaces()
	if _ghost_label != null:
		_ghost_label.visible = false


func _setup_ghost(g: Dictionary) -> void:
	_clear_ghost()
	if g.is_empty():
		return
	_ghost_cfg = g
	if String(g.get("kind", "")) == "high_ground_line":
		if g.has("pos"):
			var gp: Array = g["pos"] as Array
			_ghost_center = Vector2(float(gp[0]), float(gp[1]))
		else:
			var o: Array = g.get("search_origin", [0.0, 20.0]) as Array
			_ghost_center = _world.terrain.find_high_ground_near(Vector2(float(o[0]), float(o[1])), float(g.get("search_radius", 18.0)))
	_ghost_timer = 0.0
	_tick_ghost(0.0)


func _tick_ghost(delta: float) -> void:
	if _ghost_cfg.is_empty():
		return
	_ghost_timer -= delta
	if _ghost_timer > 0.0:
		return
	_ghost_timer = GHOST_REFRESH_SEC
	_refresh_highlights()
	var im: ImmediateMesh = _ghost_mi.mesh as ImmediateMesh
	im.clear_surfaces()
	var h_fn: Callable = _world.terrain.get_height
	var kind: String = String(_ghost_cfg.get("kind", ""))
	var label_pos: Vector2 = Vector2.INF

	if kind == "high_ground_line":
		var sq: SquadSim = _player_squad_by_role(String(_ghost_cfg.get("role", "")))
		if sq == null or _ghost_center == Vector2.INF:
			return
		if not _ghost_reached and sq.target_pos.distance_to(_ghost_center) <= HIGH_GROUND_ZONE_RADIUS:
			_ghost_reached = true
			_hud.show_callout("很好！弩手占据了高地，射程和命中都会提高。", UITheme.ACCENT_GOOD, 3.5)
		if _ghost_reached:
			_ghost_label.visible = false
			return
		var facing: Vector2 = Vector2(0.0, -1.0)
		var width: float = float(_ghost_cfg.get("width", 16.0))
		var sx: float = float(sq.formation_def.get("spacing_x", 1.65))
		var cols: int = clampi(int(round(width / maxf(0.8, sx))) + 1, 2, maxi(2, sq.get_alive_count()))
		var slots: Array[Vector2] = sq.compute_formation_slots(_ghost_center, facing, cols, sq.formation_def, sq.get_alive_count())
		var dabs: PackedVector3Array = PackedVector3Array()
		for sl in slots:
			dabs.append(Vector3(sl.x, _world.terrain.get_height(sl.x, sl.y) + 0.12, sl.y))
		GroundMarkerKit.add_dabs(im, _mat_ghost_slot, dabs, 0.9)
		GroundMarkerKit.add_ring(im, _mat_ghost_ring, _ghost_center, HIGH_GROUND_ZONE_RADIUS, 0.5, h_fn, 0.14)
		label_pos = _ghost_center
	elif kind == "flank_route":
		var cav: SquadSim = _player_squad_by_role(String(_ghost_cfg.get("role", "")))
		var tgt: SquadSim = _scenario.get_named_squad(String(_ghost_cfg.get("target", "")))
		if cav == null or tgt == null or tgt.get_fighting_count() <= 0:
			_ghost_label.visible = false
			return
		if cav.order == SquadSim.Order.ATTACK_SQUAD or cav.order == SquadSim.Order.CHARGE:
			_ghost_label.visible = false
			return
		var a: Vector2 = cav.get_centroid()
		var t: Vector2 = tgt.get_centroid()
		var f: Vector2 = tgt.target_facing.normalized() if tgt.target_facing.length_squared() > 0.01 else Vector2(0.0, 1.0)
		var side: Vector2 = Vector2(-f.y, f.x)
		if (a - t).dot(side) < 0.0:
			side = -side
		var off: float = float(_ghost_cfg.get("side_offset", 16.0))
		var flank: Vector2 = _world.terrain.clamp_position(t + side * off - f * 4.0, 6.0)
		var pts: Array[Vector2] = [a, flank, t + side * 3.0]
		GroundMarkerKit.add_ribbon(im, _mat_ghost_route, pts, 1.6, 1.8, h_fn, 0.15)
		label_pos = flank

	if label_pos != Vector2.INF:
		_ghost_label.text = String(_ghost_cfg.get("label", ""))
		_ghost_label.position = Vector3(label_pos.x, _world.terrain.get_height(label_pos.x, label_pos.y) + 3.2, label_pos.y)
		_ghost_label.visible = not _ghost_label.text.is_empty()
