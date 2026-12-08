class_name ShowcaseBattleControls
extends RefCounted
## Player-side controls for showcase battle shots that keep the tactical HUD ("hud": true):
## the real RTS camera rig is scripted, and a virtual cursor drives the same BattleView entry points as
## the mouse/keyboard (box select, right-drag formation line with the real gizmo, hotkeys).
## Every press first moves the cursor to its target; the real call happens on arrival.
##
## "ui" actions (t = shot seconds, processed in order; cursor ops wait for the previous one):
##   rts_camera  {focus: [x,z] | target ref, dist, yaw (deg), dur}   tween the real RTSCamera
##   cursor      {to, dur?}                    move only
##   box_select  {from, to, dur?}              left-drag a selection box, release = select
##   drag_line   {from, to, dur?}              right-drag a formation line for the current selection
##   click       {button: left|right, target, shift?}
##   key         {key: "F2", caption?}         keycap hint + the real hotkey handler
##   cursor_hide {}
## Targets: [x, z] ground point | "teamN:squad:M" (squad centre) | {"screen": [x, y]} (1080p px).

const VALID_OPS: Array[String] = ["rts_camera", "cursor", "box_select", "drag_line", "click", "key", "cursor_hide"]
const CURSOR_OPS: Array[String] = ["cursor", "box_select", "drag_line", "click", "key"]
const PRESS_DELAY: float = 0.08
const KEY_HINT_LEAD: float = 0.28
const SQUAD_LIFT: float = 1.0

var view: BattleView
var errors: Array[String] = []
var performed: Array[String] = []

var _overlay: ShowcaseOverlay
var _cursor: ShowcaseCursor
var _shot_id: String = ""
var _actions: Array[Dictionary] = []
var _next: int = 0
var _cur: Dictionary = {}
var _t: float = 0.0
var _cam_from: Dictionary = {}
var _cam_to: Dictionary = {}
var _cam_t0: float = 0.0
var _cam_dur: float = 0.0


func _init(p_view: BattleView, overlay: ShowcaseOverlay) -> void:
	view = p_view
	_overlay = overlay
	_cursor = overlay.cursor


func begin(shot: Dictionary) -> void:
	_shot_id = String(shot.get("id", ""))
	_actions.clear()
	for a_var in shot.get("ui", []) as Array:
		_actions.append((a_var as Dictionary).duplicate(true))
	_actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	_next = 0
	_cur = {}
	var cam0: Dictionary = shot.get("rts_camera_start", {}) as Dictionary
	if not cam0.is_empty() and view.rts_camera != null:
		var f: Vector2 = _resolve_world(cam0.get("focus", [0.0, 20.0]))
		view.rts_camera.reset_to_overview(f, float(cam0.get("dist", 40.0)), deg_to_rad(float(cam0.get("yaw", 0.0))))
	var cur0: Array = shot.get("cursor_start", []) as Array
	if cur0.size() == 2:
		_cursor.warp(Vector2(float(cur0[0]), float(cur0[1])))
		_cursor.set_shown(true, true)
	else:
		_cursor.set_shown(false, true)


func end() -> void:
	if _cursor != null:
		_cursor.release()
		_cursor.set_shown(false, true)
	if view != null and is_instance_valid(view):
		view.clear_formation_drag_preview()
		if view.hud != null:
			view.hud.set_box_select(false)


func update(t: float, delta: float) -> void:
	_t = t
	_update_camera()
	_update_cursor_action(delta)
	while _next < _actions.size():
		var a: Dictionary = _actions[_next]
		if float(a.get("t", 0.0)) > t:
			break
		if CURSOR_OPS.has(String(a.get("op", ""))) and not _cur.is_empty():
			break
		_next += 1
		_start_action(a)


func _log(op: String, detail: String) -> void:
	var line: String = "%s t=%.2f %s %s" % [_shot_id, _t, op, detail]
	performed.append(line)
	print("[Showcase]   ", line)


# =========================================================================
# Actions
# =========================================================================

func _start_action(a: Dictionary) -> void:
	var op: String = String(a.get("op", ""))
	match op:
		"rts_camera":
			_start_camera(a)
		"cursor_hide":
			_cursor.set_shown(false)
		"cursor", "click", "key":
			_cur = a.duplicate(true)
			_cursor.set_shown(true)
			if op == "key":
				_overlay.show_key_hint(String(a.get("key", "")), String(a.get("caption", "")))
				_cur["phase"] = "act"
				_cur["act_at"] = _t + KEY_HINT_LEAD
			else:
				_fly(a.get("to" if op == "cursor" else "target"), float(a.get("dur", -1.0)))
		"box_select", "drag_line":
			_cur = a.duplicate(true)
			_cursor.set_shown(true)
			_fly(a.get("from"), float(a.get("fly", -1.0)))
		_:
			errors.append("%s: unknown ui op '%s'" % [_shot_id, op])


func _fly(target: Variant, dur: float) -> void:
	var p: Variant = target_canvas(target)
	if p == null:
		errors.append("%s: unresolved cursor target %s" % [_shot_id, str(target)])
		_cur = {}
		return
	var fly: float = _cursor.fly_to(_to_overlay(p as Vector2), dur)
	_cur["phase"] = "fly"
	_cur["arrive_at"] = _t + fly


func _update_cursor_action(_delta: float) -> void:
	if _cur.is_empty():
		return
	var op: String = String(_cur.get("op", ""))
	var phase: String = String(_cur.get("phase", ""))
	match phase:
		"fly":
			if _t < float(_cur.get("arrive_at", 0.0)):
				return
			if op == "cursor":
				_log(op, str(_cur.get("to")))
				_cur = {}
			elif op == "click":
				var button: String = String(_cur.get("button", "left"))
				_cursor.click(button, "Shift" if bool(_cur.get("shift", false)) else "")
				_cur["phase"] = "act"
				_cur["act_at"] = _t + PRESS_DELAY
			else:
				_begin_drag(op)
		"act":
			if _t < float(_cur.get("act_at", 0.0)):
				return
			if op == "key":
				_press_key()
			else:
				_perform_click()
			_cur = {}
		"drag":
			_update_drag(op)


func _begin_drag(op: String) -> void:
	var start: Vector2 = _from_overlay(_cursor.tip)
	_cur["start_canvas"] = start
	_cursor.hold("right" if op == "drag_line" else "left")
	if op == "drag_line":
		var g: Variant = _ground_at(start)
		if g == null:
			errors.append("%s: drag_line start is off the terrain" % _shot_id)
			_cursor.release()
			_cur = {}
			return
		_cur["start_ground"] = g
	var to: Variant = target_canvas(_cur.get("to"))
	if to == null:
		errors.append("%s: unresolved drag target %s" % [_shot_id, str(_cur.get("to"))])
		_cursor.release()
		_cur = {}
		return
	var dur: float = float(_cur.get("dur", 1.2))
	_cursor.drag_to(_to_overlay(to as Vector2), dur)
	_cur["phase"] = "drag"
	_cur["release_at"] = _t + dur + float(_cur.get("hold", 0.25))


func _update_drag(op: String) -> void:
	var here: Vector2 = _from_overlay(_cursor.tip)
	var start: Vector2 = _cur["start_canvas"] as Vector2
	if op == "box_select":
		var min_p: Vector2 = Vector2(minf(start.x, here.x), minf(start.y, here.y))
		view.hud.set_box_select(true, Rect2(min_p, (here - start).abs()))
		if _t >= float(_cur.get("release_at", 0.0)):
			view.hud.set_box_select(false)
			view.showcase_box_select(start, here, false)
			_cursor.release()
			_log(op, "%d squad(s) selected" % view.selected_squad_ids.size())
			_cur = {}
		return
	var g: Variant = _ground_at(here)
	if g != null:
		_cur["cur_ground"] = g
	var from_g: Vector2 = _cur["start_ground"] as Vector2
	var to_g: Vector2 = _cur.get("cur_ground", from_g) as Vector2
	if from_g.distance_to(to_g) > 0.5:
		view.preview_formation_drag(view.selected_squad_ids, from_g, to_g, false, here)
	if _t >= float(_cur.get("release_at", 0.0)):
		view.clear_formation_drag_preview()
		var plan: Array[Dictionary] = view.commit_formation_drag(view.selected_squad_ids, from_g, to_g, false)
		_cursor.release()
		_log(op, "%d squad(s) from %s to %s" % [plan.size(), str(from_g.round()), str(to_g.round())])
		_cur = {}


func _perform_click() -> void:
	var p: Variant = target_canvas(_cur.get("target"))
	if p == null:
		errors.append("%s: click target vanished" % _shot_id)
		return
	var button: String = String(_cur.get("button", "left"))
	view.showcase_click(button, p as Vector2, bool(_cur.get("shift", false)))
	_log("click", "%s %s -> %d selected" % [button, str(_cur.get("target")), view.selected_squad_ids.size()])


func _press_key() -> void:
	var key_name: String = String(_cur.get("key", ""))
	var code: Key = OS.find_keycode_from_string(key_name)
	if code == KEY_NONE:
		errors.append("%s: unknown key '%s'" % [_shot_id, key_name])
		return
	view.showcase_key(code, false)
	_log("key", key_name)


# =========================================================================
# Targets & coordinates
# =========================================================================

func _resolve_world(ref: Variant) -> Vector2:
	if ref is Array and (ref as Array).size() == 2:
		return Vector2(float((ref as Array)[0]), float((ref as Array)[1]))
	if ref is String and view.world != null:
		var sq: SquadSim = ShowcaseBattlePrep.resolve_squad(view.world, String(ref))
		if sq != null:
			return sq.get_centroid()
	return Vector2.ZERO


## Canvas position of a target (null when behind the camera / unresolvable).
func target_canvas(ref: Variant) -> Variant:
	if ref is Dictionary and (ref as Dictionary).has("screen"):
		var sc: Array = (ref as Dictionary).get("screen", []) as Array
		return Vector2(float(sc[0]), float(sc[1])) / _overlay.canvas_factor
	if view.world == null or view.rts_camera == null or view.rts_camera.camera == null:
		return null
	if ref is String and ShowcaseBattlePrep.resolve_squad(view.world, String(ref)) == null:
		return null
	var xz: Vector2 = _resolve_world(ref)
	var lift: float = SQUAD_LIFT if ref is String else 0.0
	var p3: Vector3 = Vector3(xz.x, view.world.terrain.get_height(xz.x, xz.y) + lift, xz.y)
	var cam: Camera3D = view.rts_camera.camera
	if cam.is_position_behind(p3):
		return null
	return cam.unproject_position(p3)


func _ground_at(canvas_pos: Vector2) -> Variant:
	var pick: Dictionary = view.rts_camera.screen_to_ground(canvas_pos)
	if not bool(pick["hit"]):
		return null
	var gp: Vector3 = pick["pos"] as Vector3
	return Vector2(gp.x, gp.z)


func _to_overlay(canvas_pos: Vector2) -> Vector2:
	return canvas_pos * _overlay.canvas_factor


func _from_overlay(overlay_pos: Vector2) -> Vector2:
	return overlay_pos / _overlay.canvas_factor


# =========================================================================
# RTS camera (the real rig, eased between poses; distance stays within the game's zoom limits)
# =========================================================================

func _start_camera(a: Dictionary) -> void:
	var rig: RTSCamera = view.rts_camera
	_cam_from = {"focus": rig.focus_xz, "dist": rig.distance, "yaw": rad_to_deg(rig.yaw_rad)}
	_cam_to = _cam_from.duplicate()
	if a.has("focus"):
		_cam_to["focus"] = _resolve_world(a.get("focus"))
	if a.has("dist"):
		_cam_to["dist"] = float(a.get("dist"))
	if a.has("yaw"):
		_cam_to["yaw"] = float(a.get("yaw"))
	_cam_t0 = _t
	_cam_dur = maxf(0.0, float(a.get("dur", 0.0)))
	_log("rts_camera", str(a))


func _update_camera() -> void:
	if _cam_to.is_empty():
		return
	var k: float = 1.0 if _cam_dur <= 0.0 else clampf((_t - _cam_t0) / _cam_dur, 0.0, 1.0)
	var e: float = k * k * (3.0 - 2.0 * k)
	var focus: Vector2 = (_cam_from["focus"] as Vector2).lerp(_cam_to["focus"] as Vector2, e)
	var dist: float = lerpf(float(_cam_from["dist"]), float(_cam_to["dist"]), e)
	var yaw: float = lerpf(float(_cam_from["yaw"]), float(_cam_to["yaw"]), e)
	view.rts_camera.reset_to_overview(focus, dist, deg_to_rad(yaw))
	if k >= 1.0:
		_cam_to = {}
