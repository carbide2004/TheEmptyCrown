class_name ShowcaseCampaignShot
extends RefCounted
## One campaign-map showcase shot ("kind": "campaign" in data/showcase.json): builds the fixture world
## (ShowcaseFixtures), hosts the real campaign scene (CampaignView in showcase mode) on the tree root,
## drives its camera rig, time flow and player orders, and plays the virtual cursor. Every click/press
## first flies the cursor to its target and only then performs the real call (causality on screen).
##
## Action vocabulary (each action has "t" in shot seconds and an optional "wait_for" gate):
##   camera        {target?, follow?, dist?, yaw?, pitch?, dur?, orbit?}  (yaw/pitch/orbit in degrees)
##   time_speed    {x}                         camp {on}
##   cursor        {to, dur?}                  move only (to: target ref, see _resolve_canvas)
##   click         {button: left|right|alt_left, target, modifier?}   real map click at the target
##   press         {anchor, repeat?, interval?, modifier?}            press a HUD control by anchor_id
##   select_option {anchor, index}             click an OptionButton and pick an item
##   order         {order: move|interact|intercept, target}           direct order (no cursor)
##   scroll        {anchor, to (0..1 of the scroll range), dur}      cursor to a ScrollContainer, then scroll it
##   close_modal   {modal}                     cursor_hide {}         wait {}
## Map target refs: "player" | "settlement:<id>" | "party:<id>" | "siege_leader:<settlement_id>" (the marshal
## leading the siege operation against that settlement) | [x, z].

const CAMPAIGN_SCENE: String = "res://scenes/campaign.tscn"
const VALID_OPS: Array[String] = [
	"camera", "time_speed", "camp", "cursor", "click", "press", "select_option", "order", "close_modal",
	"cursor_hide", "wait", "scroll",
]
const CURSOR_OPS: Array[String] = ["cursor", "click", "press", "select_option", "scroll"]
const VALID_WAITS: Array[String] = [
	"", "settlement_open", "encounter_open", "party_open", "character_open", "no_modal", "player_idle",
	"kingdom_open", "encyclopedia_open",
]
const VALID_MODALS: Array[String] = ["settlement", "encounter", "party", "character", "kingdom", "encyclopedia"]
## The game is authored for a 1600x900 canvas (stretch mode canvas_items), so a 1080p player sees the
## HUD at 1.2x. Campaign shots render the HUD at that same scale; the overlay compensates.
const UI_BASE_SIZE: Vector2i = Vector2i(1600, 900)
## Visual lift above the ground for cursor targets on the map (token / miniature centres).
const PARTY_LIFT: float = 1.8
const SETTLEMENT_LIFT: float = 2.4
const PRESS_DELAY: float = 0.07
## A target that is not resolvable yet (panel still building, row not laid out) is retried this long.
const SEEK_TIMEOUT: float = 1.5

var map: CampaignView
var world: CampaignWorld
var hud: CampaignHUD
var rig: CampaignCamera
var errors: Array[String] = []
## Human-readable log of performed actions (t, op, detail) for render logs and tests.
var performed: Array[String] = []

var _tree: SceneTree
var _overlay: ShowcaseOverlay
var _cursor: ShowcaseCursor
var _shot_id: String = ""
var _actions: Array[Dictionary] = []
var _next: int = 0
var _cur: Dictionary = {} # in-flight cursor action state
var _t: float = 0.0
var _prev_scale_size: Vector2i = Vector2i.ZERO

# Camera state (focus xz, distance, yaw deg, pitch offset deg) + active tween / follow / orbit.
var _focus: Vector2 = Vector2.ZERO
var _dist: float = 60.0
var _yaw: float = 0.0
var _pitch: float = 0.0
var _cam_from: Dictionary = {}
var _cam_to: Dictionary = {}
var _cam_t0: float = 0.0
var _cam_dur: float = 0.0
var _follow: Variant = null
var _orbit: float = 0.0


## Builds the fixture world and instances the campaign scene on `tree.root`. Returns null on failure.
static func begin(tree: SceneTree, shot: Dictionary, fixture: Dictionary, registry: DataRegistry,
		overlay: ShowcaseOverlay) -> ShowcaseCampaignShot:
	var cs: ShowcaseCampaignShot = ShowcaseCampaignShot.new()
	if not cs._begin(tree, shot, fixture, registry, overlay):
		cs.end()
		return null
	return cs


func _begin(tree: SceneTree, shot: Dictionary, fixture: Dictionary, registry: DataRegistry,
		overlay: ShowcaseOverlay) -> bool:
	_tree = tree
	_overlay = overlay
	_cursor = overlay.cursor
	_shot_id = String(shot.get("id", ""))
	var fx_errors: Array[String] = []
	world = ShowcaseFixtures.build(fixture, registry, fx_errors)
	errors.append_array(fx_errors)
	if world == null:
		return false
	for a_var in shot.get("actions", []) as Array:
		_actions.append((a_var as Dictionary).duplicate(true))
	_actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))

	_prev_scale_size = tree.root.content_scale_size
	tree.root.content_scale_size = UI_BASE_SIZE
	overlay.set_canvas_factor(float(tree.root.size.y) / float(UI_BASE_SIZE.y) if tree.root.size.y > 0 else 1.0)

	GameSession.start_campaign_mode(world)
	var packed: PackedScene = load(CAMPAIGN_SCENE) as PackedScene
	if packed == null:
		errors.append("cannot load %s" % CAMPAIGN_SCENE)
		return false
	map = packed.instantiate() as CampaignView
	if map == null:
		errors.append("campaign scene root is not a CampaignView")
		return false
	map.name = "ShowcaseCampaign"
	tree.root.add_child(map)
	tree.current_scene = map
	hud = map.get_hud()
	rig = map.get_camera_rig()
	if hud == null or rig == null or map.get_campaign() != world:
		errors.append("campaign view did not start on the fixture world")
		return false
	hud.visible = bool(shot.get("hud", true))
	map.showcase_vision_radius = float(shot.get("vision_radius", -1.0))

	var cam0: Dictionary = shot.get("camera_start", {}) as Dictionary
	_focus = _resolve_world(cam0.get("target", "player"))
	_dist = float(cam0.get("dist", 54.0))
	_yaw = float(cam0.get("yaw", 0.0))
	_pitch = float(cam0.get("pitch", 0.0))
	_follow = cam0.get("target", "player") if bool(cam0.get("follow", false)) else null
	_orbit = float(cam0.get("orbit", 0.0))
	_apply_camera()

	var cur0: Array = shot.get("cursor_start", []) as Array
	if cur0.size() == 2:
		_cursor.warp(Vector2(float(cur0[0]), float(cur0[1])))
		_cursor.set_shown(true, true)
	else:
		_cursor.set_shown(false, true)
	return true


func end() -> void:
	if _cursor != null:
		_cursor.set_shown(false, true)
	if map != null and is_instance_valid(map):
		if map.get_parent() != null:
			map.get_parent().remove_child(map)
		map.free()
	map = null
	if _tree != null:
		if _tree.current_scene == null or not is_instance_valid(_tree.current_scene):
			_tree.current_scene = null
		if _prev_scale_size != Vector2i.ZERO:
			_tree.root.content_scale_size = _prev_scale_size
	if _overlay != null:
		_overlay.set_canvas_factor(1.0)
	if GameSession.active_campaign == world:
		GameSession.active_campaign = null


func update(t: float, delta: float) -> void:
	_t = t
	if map == null:
		return
	_update_cursor_action(delta)
	while _next < _actions.size():
		var a: Dictionary = _actions[_next]
		if float(a.get("t", 0.0)) > t or not _wait_ok(String(a.get("wait_for", ""))):
			break
		var op: String = String(a.get("op", ""))
		if CURSOR_OPS.has(op) and not _cur.is_empty():
			break
		_next += 1
		_start_action(a)
	_update_camera(delta)
	map.showcase_pointer = _from_overlay(_cursor.tip) if _cursor.is_shown() else Vector2(-10000.0, -10000.0)


# =========================================================================
# Actions
# =========================================================================

func _wait_ok(cond: String) -> bool:
	match cond:
		"settlement_open":
			return hud.settlement_modal.visible
		"encounter_open":
			return hud.battle_group_modal.visible
		"party_open":
			return hud.party_modal.visible
		"character_open":
			return hud.character_modal.visible
		"kingdom_open":
			return hud.kingdom_modal.visible
		"encyclopedia_open":
			return hud.encyclopedia_modal.visible
		"no_modal":
			return not hud.is_any_modal_open()
		"player_idle":
			return not world.player.is_moving
	return true


func _log(op: String, detail: String) -> void:
	var line: String = "%s t=%.2f %s %s" % [_shot_id, _t, op, detail]
	performed.append(line)
	print("[Showcase]   ", line)


func _start_action(a: Dictionary) -> void:
	var op: String = String(a.get("op", ""))
	match op:
		"camera":
			_start_camera(a)
		"time_speed":
			world.time_speed = float(a.get("x", 1.0))
			_log(op, "x%.1f" % world.time_speed)
		"camp":
			world.time_paused = false
			world.set_waiting_in_camp(bool(a.get("on", true)))
			_log(op, str(bool(a.get("on", true))))
		"order":
			_do_order(String(a.get("order", "")), a.get("target", ""))
		"close_modal":
			_close_modal(String(a.get("modal", "")))
		"cursor_hide":
			_cursor.set_shown(false)
		"wait":
			pass
		"cursor", "click", "press", "select_option", "scroll":
			_cur = a.duplicate(true)
			_cur["phase"] = "seek"
			_cur["seek_until"] = _t + SEEK_TIMEOUT
			_cur["repeat_left"] = int(a.get("repeat", 1))
			_cursor.set_shown(true)
			_fly_to_action_target()
		_:
			errors.append("unknown op '%s'" % op)


## Canvas position of the current cursor action's target (null when it cannot be resolved).
func _cur_target_canvas() -> Variant:
	var op: String = String(_cur.get("op", ""))
	if op == "press" or op == "select_option" or op == "scroll":
		var ctrl: Control = find_anchor(String(_cur.get("anchor", "")))
		return ctrl.get_global_rect().get_center() if ctrl != null else null
	if op == "cursor":
		return _resolve_canvas(_cur.get("to", ""))
	return _resolve_canvas(_cur.get("target", ""))


func _fly_to_action_target() -> void:
	var p: Variant = _cur_target_canvas()
	if p == null:
		if _t < float(_cur.get("seek_until", 0.0)):
			return # retried from _update_cursor_action
		errors.append("%s: unresolved target %s" % [_shot_id, str(_cur)])
		_log(String(_cur.get("op", "")), "UNRESOLVED %s" % str(_cur.get("anchor", _cur.get("target", _cur.get("to", "")))))
		_cur = {}
		return
	# A scroll's "dur" is the scroll itself: the cursor flies there at its natural speed.
	var dur: float = -1.0 if String(_cur.get("op", "")) == "scroll" else float(_cur.get("dur", -1.0))
	var fly: float = _cursor.fly_to(_to_overlay(p as Vector2), dur)
	_cur["arrive_at"] = _t + fly
	_cur["phase"] = "fly"


func _update_cursor_action(_delta: float) -> void:
	if _cur.is_empty():
		return
	var op: String = String(_cur.get("op", ""))
	var phase: String = String(_cur.get("phase", "fly"))
	if phase == "seek":
		_fly_to_action_target()
		return
	if phase == "scrolling":
		_update_scroll()
		return
	if phase == "fly":
		var p: Variant = _cur_target_canvas()
		if p != null and op != "scroll":
			_cursor.retarget(_to_overlay(p as Vector2))
		if _t < float(_cur.get("arrive_at", 0.0)):
			return
		if op == "cursor":
			_log(op, str(_cur.get("to", "")))
			_cur = {}
			return
		if op == "scroll":
			_begin_scroll()
			return
		var button: String = String(_cur.get("button", "left"))
		_cursor.click(button, String(_cur.get("modifier", "")))
		_cur["phase"] = "act"
		_cur["act_at"] = _t + PRESS_DELAY
		return
	if phase == "act":
		if _t < float(_cur.get("act_at", 0.0)):
			return
		match op:
			"click":
				_perform_click()
				_cur = {}
			"press":
				_perform_press()
				var left: int = int(_cur.get("repeat_left", 1)) - 1
				_cur["repeat_left"] = left
				if left > 0:
					_cur["phase"] = "fly"
					_cur["arrive_at"] = _t + float(_cur.get("interval", 0.4))
				else:
					_cur = {}
			"select_option":
				_pick_option()
				_cur = {}


func _begin_scroll() -> void:
	var sc: ScrollContainer = find_anchor(String(_cur.get("anchor", ""))) as ScrollContainer
	if sc == null:
		errors.append("%s: anchor '%s' is not a ScrollContainer" % [_shot_id, String(_cur.get("anchor", ""))])
		_cur = {}
		return
	var bar: VScrollBar = sc.get_v_scroll_bar()
	var span: float = maxf(0.0, bar.max_value - bar.page)
	_cur["phase"] = "scrolling"
	_cur["from_v"] = float(sc.scroll_vertical)
	_cur["to_v"] = clampf(float(_cur.get("to", 1.0)), 0.0, 1.0) * span
	_cur["scroll_t0"] = _t
	_log("scroll", "%s 0..%.0f px" % [String(_cur.get("anchor", "")), span])


func _update_scroll() -> void:
	var sc: ScrollContainer = find_anchor(String(_cur.get("anchor", ""))) as ScrollContainer
	if sc == null:
		_cur = {}
		return
	var dur: float = maxf(0.1, float(_cur.get("dur", 2.0)))
	var k: float = clampf((_t - float(_cur["scroll_t0"])) / dur, 0.0, 1.0)
	var e: float = k * k * (3.0 - 2.0 * k)
	sc.scroll_vertical = roundi(lerpf(float(_cur["from_v"]), float(_cur["to_v"]), e))
	if k >= 1.0:
		_cur = {}


func _perform_click() -> void:
	var button: String = String(_cur.get("button", "left"))
	var p: Variant = _cur_target_canvas()
	if p == null:
		return
	if _cur.has("order"):
		_do_order(String(_cur.get("order", "")), _cur.get("target", ""))
	else:
		map.showcase_map_click(button, p as Vector2, bool(_cur.get("force", false)))
	_log("click", "%s %s" % [button, str(_cur.get("target", ""))])


func _perform_press() -> void:
	var anchor: String = String(_cur.get("anchor", ""))
	var ctrl: Control = find_anchor(anchor)
	if ctrl == null:
		errors.append("%s: anchor '%s' not found at press time" % [_shot_id, anchor])
		return
	if ctrl is BaseButton:
		var btn: BaseButton = ctrl as BaseButton
		if btn.disabled:
			errors.append("%s: anchor '%s' is disabled" % [_shot_id, anchor])
			_log("press", "%s (disabled)" % anchor)
			return
		btn.pressed.emit()
	_log("press", anchor)


## Picks an OptionButton item at the cursor (its popup list is not opened: embedded popup windows
## render above every canvas layer, so the virtual cursor would vanish behind it).
func _pick_option() -> void:
	var anchor: String = String(_cur.get("anchor", ""))
	var opt: OptionButton = find_anchor(anchor) as OptionButton
	if opt == null:
		errors.append("%s: anchor '%s' is not an OptionButton" % [_shot_id, anchor])
		return
	var idx: int = clampi(int(_cur.get("index", 0)), 0, maxi(0, opt.item_count - 1))
	opt.select(idx)
	opt.item_selected.emit(idx)
	_log("select_option", "%s -> %d" % [anchor, idx])


func _do_order(order: String, target: Variant) -> void:
	var ref: String = String(target) if target is String else ""
	match order:
		"move":
			world.order_move_to(_resolve_world(target))
		"interact":
			world.order_interact_settlement(ref.trim_prefix("settlement:"))
		"intercept":
			world.order_intercept_bandit(ref.trim_prefix("party:"))
		_:
			errors.append("unknown order '%s'" % order)
			return
	_log("order", "%s %s" % [order, str(target)])


func _close_modal(which: String) -> void:
	match which:
		"settlement":
			hud.settlement_modal.close_modal()
		"party":
			hud.party_modal.close_modal()
		"character":
			hud.character_modal.close_modal()
		"kingdom":
			hud.kingdom_modal.close_modal()
		"encyclopedia":
			hud.encyclopedia_modal.close_modal()
		"encounter":
			hud.battle_group_modal.close_modal()
	_log("close_modal", which)


## Finds a control by anchor id: the HUD anchor registry first, then any node carrying the meta.
func find_anchor(anchor_id: String) -> Control:
	if anchor_id.is_empty() or hud == null:
		return null
	var reg: Control = hud.get_anchor(anchor_id)
	if reg != null and reg.is_visible_in_tree():
		return reg
	return find_anchor_in(map, anchor_id)


static func find_anchor_in(root: Node, anchor_id: String) -> Control:
	if root == null:
		return null
	if root is Control and String(root.get_meta("anchor_id", "")) == anchor_id and (root as Control).is_visible_in_tree():
		return root as Control
	for ch in root.get_children():
		var hit: Control = find_anchor_in(ch, anchor_id)
		if hit != null:
			return hit
	return null


# =========================================================================
# Targets & coordinates
# =========================================================================

## World xz of a target ref: "player", "settlement:<id>", "party:<id>" or [x, z].
func _resolve_world(ref: Variant) -> Vector2:
	if ref is Array and (ref as Array).size() == 2:
		return Vector2(float((ref as Array)[0]), float((ref as Array)[1]))
	var s: String = String(ref)
	if s == "player":
		return world.player.pos
	if s.begins_with("settlement:"):
		var st: CampaignSettlement = world.get_settlement(s.trim_prefix("settlement:"))
		if st != null:
			return st.pos
	if s.begins_with("party:"):
		var p: CampaignParty = world.get_ai_party(s.trim_prefix("party:"))
		if p != null:
			return p.pos
	if s.begins_with("siege_leader:"):
		var leader: CampaignParty = siege_leader(s.trim_prefix("siege_leader:"))
		if leader != null:
			return leader.pos
	return world.player.pos


## Lord leading the active siege operation against `settlement_id` (null when there is none).
func siege_leader(settlement_id: String) -> CampaignParty:
	var siege: Dictionary = world.sieges.get_for_settlement(settlement_id)
	var ids: Array = siege.get("attacker_party_ids", []) as Array
	return world.get_lord(String(ids[0])) if not ids.is_empty() else null


## Canvas (UI) position of a target: map refs are projected through the campaign camera;
## "anchor:<id>" uses the control centre; {"screen": [x, y]} is given in 1080p video pixels.
func _resolve_canvas(ref: Variant) -> Variant:
	if ref is Dictionary and (ref as Dictionary).has("screen"):
		var sc: Array = (ref as Dictionary).get("screen", []) as Array
		return Vector2(float(sc[0]), float(sc[1])) / _overlay.canvas_factor
	var s: String = String(ref) if ref is String else ""
	if s.begins_with("anchor:"):
		var ctrl: Control = find_anchor(s.trim_prefix("anchor:"))
		return ctrl.get_global_rect().get_center() if ctrl != null else null
	var xz: Vector2 = _resolve_world(ref)
	var lift: float = SETTLEMENT_LIFT if s.begins_with("settlement:") else PARTY_LIFT
	var cam: Camera3D = rig.camera
	var ground: float = maxf(0.0, world.terrain.get_height(xz.x, xz.y))
	var p3: Vector3 = Vector3(xz.x, ground + lift, xz.y)
	if cam.is_position_behind(p3):
		return null
	return cam.unproject_position(p3)


func _to_overlay(canvas_pos: Vector2) -> Vector2:
	return canvas_pos * _overlay.canvas_factor


func _from_overlay(overlay_pos: Vector2) -> Vector2:
	return overlay_pos / _overlay.canvas_factor


# =========================================================================
# Camera
# =========================================================================

func _start_camera(a: Dictionary) -> void:
	_cam_from = {"focus": _focus, "dist": _dist, "yaw": _yaw, "pitch": _pitch}
	_cam_to = _cam_from.duplicate()
	if a.has("target"):
		_cam_to["target"] = a.get("target")
	if a.has("dist"):
		_cam_to["dist"] = float(a.get("dist"))
	if a.has("yaw"):
		_cam_to["yaw"] = float(a.get("yaw"))
	if a.has("pitch"):
		_cam_to["pitch"] = float(a.get("pitch"))
	_cam_t0 = _t
	_cam_dur = float(a.get("dur", 0.0))
	if a.has("follow"):
		_follow = a.get("target", "player") if bool(a.get("follow")) else null
	if a.has("orbit"):
		_orbit = float(a.get("orbit"))
	if _cam_dur <= 0.0:
		_cam_dur = 0.0
	_log("camera", str(a))


func _update_camera(delta: float) -> void:
	_yaw += _orbit * delta
	if not _cam_to.is_empty():
		var k: float = 1.0 if _cam_dur <= 0.0 else clampf((_t - _cam_t0) / _cam_dur, 0.0, 1.0)
		var e: float = k * k * (3.0 - 2.0 * k)
		var to_focus: Vector2 = _resolve_world(_cam_to["target"]) if _cam_to.has("target") else (_cam_from["focus"] as Vector2)
		_focus = (_cam_from["focus"] as Vector2).lerp(to_focus, e)
		_dist = lerpf(float(_cam_from["dist"]), float(_cam_to["dist"]), e)
		# Orbit keeps adding on top of the tweened yaw (the tween base itself advances with the orbit).
		_cam_from["yaw"] = float(_cam_from["yaw"]) + _orbit * delta
		_cam_to["yaw"] = float(_cam_to["yaw"]) + _orbit * delta
		_yaw = lerpf(float(_cam_from["yaw"]), float(_cam_to["yaw"]), e)
		_pitch = lerpf(float(_cam_from["pitch"]), float(_cam_to["pitch"]), e)
		if k >= 1.0:
			_cam_to = {}
	elif _follow != null:
		_focus = _focus.lerp(_resolve_world(_follow), minf(1.0, delta * 4.0))
	_apply_camera()


func _apply_camera() -> void:
	if rig != null:
		rig.reset_to(_focus, _dist, deg_to_rad(_yaw), _pitch)
