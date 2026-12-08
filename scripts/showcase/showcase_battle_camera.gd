class_name ShowcaseBattleCamera
extends RefCounted
## Scripted battle camera + impact slow motion for showcase battle shots.
## Ported from the legacy 3D prologue director (_update_camera / _update_slowmo / _resolve_target).
##
## Camera keys (shot "camera" array): {t, dur, target, from{dist,yaw,pitch,lift,dx,dz,fov}, to{...}, blend, follow, point:[x,y,z]}
##   A new key blends (default 1.2s, 0 = hard cut) from the pose the previous key left the camera in.
##   target = contact | team0 | team1 | teamN:squad:M | point
##   yaw 0 puts the camera on the +Z side of the focus looking toward -Z; yaw 90 puts it on +X.
## Slow motion (shot "slowmo"): {on: "first_impact", scale, hold, ease_out, fallback_t}

const VALID_TARGETS: Array[String] = ["contact", "team0", "team1", "point"]
const POSE_KEYS: Array[String] = ["dist", "yaw", "pitch", "lift", "dx", "dz", "fov"]
const POSE_DEFAULTS: Dictionary = {"dist": 20.0, "yaw": 0.0, "pitch": 10.0, "lift": 0.0, "dx": 0.0, "dz": 0.0, "fov": 42.0}

var camera: Camera3D
var view: BattleView
var attributes: CameraAttributesPractical

var _keys: Array[Dictionary] = []
var _slowmo: Dictionary = {}
var _focus: Vector3 = Vector3.ZERO
var _focus_ready: bool = false
var _key_index: int = -1
var _pose: Dictionary = {}
var _blend_from: Dictionary = {}
var _impacts_seen: int = 0
var _slowmo_t: float = -1.0
var _slowmo_used: bool = false
## Shot time at which the slow motion kicked in (-1 = never). Logged by the director for tuning.
var slowmo_started_at: float = -1.0


func _init(p_camera: Camera3D, p_view: BattleView) -> void:
	camera = p_camera
	view = p_view
	attributes = CameraAttributesPractical.new()
	attributes.dof_blur_far_enabled = true
	attributes.dof_blur_amount = 0.04
	camera.attributes = attributes


static func is_valid_target(target: String) -> bool:
	return VALID_TARGETS.has(target) or ShowcaseBattlePrep.is_valid_squad_ref(target)


func begin(shot: Dictionary) -> void:
	_keys.clear()
	for k_var in shot.get("camera", []) as Array:
		if k_var is Dictionary:
			_keys.append(k_var as Dictionary)
	_keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	_slowmo = shot.get("slowmo", {}) as Dictionary
	_focus_ready = false
	_key_index = -1
	_pose = {}
	_blend_from = {}
	_slowmo_t = -1.0
	_slowmo_used = false
	slowmo_started_at = -1.0
	_impacts_seen = view.cinematic_impacts if view != null else 0
	if view != null:
		view.time_scale = 1.0


## Advances slow motion (sim time scale) and places the camera for shot time `t` (video seconds).
func update(t: float, delta: float) -> void:
	_update_slowmo(t, delta)
	_update_camera(t, delta)


func _update_slowmo(t: float, delta: float) -> void:
	if view == null:
		return
	if _slowmo.is_empty():
		view.time_scale = 1.0
		return
	if not _slowmo_used:
		var hit: bool = view.cinematic_impacts > _impacts_seen
		var fallback_t: float = float(_slowmo.get("fallback_t", -1.0))
		if hit or (fallback_t >= 0.0 and t >= fallback_t):
			_slowmo_used = true
			_slowmo_t = 0.0
			slowmo_started_at = t
	if _slowmo_t >= 0.0:
		_slowmo_t += delta
		var hold: float = float(_slowmo.get("hold", 1.2))
		var scale_v: float = float(_slowmo.get("scale", 0.35))
		var ease_out: float = maxf(0.01, float(_slowmo.get("ease_out", 0.9)))
		if _slowmo_t < hold:
			view.time_scale = scale_v
		else:
			view.time_scale = lerpf(scale_v, 1.0, smoothstep(0.0, 1.0, (_slowmo_t - hold) / ease_out))
	else:
		view.time_scale = 1.0


## Shot-level fast-forward ramp ("speed": [{t, x}, ...]): piecewise-linear sim speed multiplier
## in shot time, combined (multiplied) with slow motion by the director. 1.0 outside/without keys.
static func speed_at(keys: Array, t: float) -> float:
	if keys.is_empty():
		return 1.0
	var prev_t: float = -INF
	var prev_x: float = 1.0
	for k_var in keys:
		var k: Dictionary = k_var as Dictionary
		var kt: float = float(k.get("t", 0.0))
		var kx: float = float(k.get("x", 1.0))
		if t < kt:
			if prev_t == -INF:
				return 1.0 # before the first key
			return lerpf(prev_x, kx, clampf((t - prev_t) / maxf(0.001, kt - prev_t), 0.0, 1.0))
		prev_t = kt
		prev_x = kx
	return prev_x


static func _ease(x: float) -> float:
	return lerpf(x, 0.5 - 0.5 * cos(PI * x), 0.72)


func _active_index(t: float) -> int:
	var idx: int = 0
	for i in range(_keys.size()):
		if float(_keys[i].get("t", 0.0)) <= t + 0.0001:
			idx = i
	return idx


func resolve_target(target: String, key: Dictionary) -> Vector3:
	if target == "point":
		var p: Array = key.get("point", [0.0, 0.0, 0.0]) as Array
		return Vector3(float(p[0]), float(p[1]), float(p[2]))
	var w: BattleWorld = view.world if view != null else null
	if w == null:
		return _focus
	var acc: Vector2 = Vector2.ZERO
	var n: int = 0
	if target.begins_with("team") and target.contains(":"):
		var sq: SquadSim = ShowcaseBattlePrep.resolve_squad(w, target)
		if sq != null and sq.get_alive_count() > 0:
			acc = sq.get_centroid()
			n = 1
	elif target == "team0" or target == "team1":
		var team: int = 0 if target == "team0" else 1
		for sq in w.squads:
			if sq.team == team and sq.get_alive_count() > 0:
				acc += sq.get_centroid()
				n += 1
	else: # contact: midpoint of the closest pair of opposing fighting squads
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


static func _key_pose(cf: Dictionary, ct: Dictionary, e: float) -> Dictionary:
	var pose: Dictionary = {}
	for k: String in POSE_KEYS:
		var a: float = float(cf.get(k, POSE_DEFAULTS[k]))
		pose[k] = lerpf(a, float(ct.get(k, a)), e)
	return pose


func _update_camera(t: float, delta: float) -> void:
	if _keys.is_empty() or camera == null:
		return
	var idx: int = _active_index(t)
	var key: Dictionary = _keys[idx]
	var key_t: float = float(key.get("t", 0.0))
	if idx != _key_index:
		# Blend from wherever the previous key left the camera instead of hard-cutting.
		_blend_from = _pose.duplicate() if _key_index >= 0 else {}
		_key_index = idx
	var dur: float = maxf(0.01, float(key.get("dur", 1.0)))
	var e: float = _ease(clampf((t - key_t) / dur, 0.0, 1.0))
	var cf: Dictionary = key.get("from", {}) as Dictionary
	var ct: Dictionary = key.get("to", cf) as Dictionary
	var pose: Dictionary = _key_pose(cf, ct, e)
	var blend: float = float(key.get("blend", 1.2))
	if not _blend_from.is_empty() and blend > 0.0:
		var u: float = smoothstep(0.0, 1.0, (t - key_t) / blend)
		for k: String in POSE_KEYS:
			pose[k] = lerpf(float(_blend_from[k]), float(pose[k]), u)
	_pose = pose
	var target: Vector3 = resolve_target(String(key.get("target", "contact")), key)
	if not _focus_ready:
		_focus = target
		_focus_ready = true
	else:
		var follow: float = float(key.get("follow", 2.6))
		_focus = _focus.lerp(target, 1.0 - exp(-follow * maxf(delta, 0.0)))
	var dist: float = float(pose["dist"])
	var yaw: float = deg_to_rad(float(pose["yaw"]))
	var pitch: float = deg_to_rad(float(pose["pitch"]))
	var focus: Vector3 = _focus + Vector3(float(pose["dx"]), float(pose["lift"]), float(pose["dz"]))
	var horiz: float = cos(pitch) * dist
	var pos: Vector3 = focus + Vector3(sin(yaw) * horiz, sin(pitch) * dist, cos(yaw) * horiz)
	if view != null and view.world != null:
		pos.y = maxf(pos.y, view.world.terrain.get_height(pos.x, pos.z) + 1.4)
	camera.fov = float(pose["fov"])
	camera.global_position = pos
	if not pos.is_equal_approx(focus):
		camera.look_at(focus, Vector3.UP)
	var focal: float = pos.distance_to(focus)
	attributes.dof_blur_far_distance = focal * 1.9
	attributes.dof_blur_far_transition = focal * 2.2
	attributes.dof_blur_amount = 0.04
	_sync_battle_camera(focal)


func _sync_battle_camera(focal: float) -> void:
	# Soldier sprites billboard toward the RTS rig camera: keep it glued to the cinematic camera.
	if view != null and view.rts_camera != null and view.rts_camera.camera != null:
		view.rts_camera.camera.global_transform = camera.global_transform
		view.rts_camera.camera.fov = camera.fov
		# Battle audio attenuates ambience/impacts by the rig distance.
		view.rts_camera.distance = focal
