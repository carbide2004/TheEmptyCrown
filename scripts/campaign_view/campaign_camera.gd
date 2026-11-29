class_name CampaignCamera
extends Node3D
## 360-degree rotatable & zoomable 3D tabletop sandbox camera for Calardia's 6-kingdom overworld map.
## Controls:
## - Left-Mouse drag / Middle-Mouse drag / Q & E: smooth 360° yaw rotation (+ gentle pitch tilt on vertical drag)
## - Mouse Wheel: smooth zoom from diorama hero view (22m) to full 6-kingdom continental overview (152m)
## - WASD / Arrow keys: pan relative to camera yaw
## - Screen-to-terrain accurate ray-marching against CampaignTerrain

const MIN_DISTANCE: float = 22.0
const MAX_DISTANCE: float = 152.0
const MIN_PITCH_OFFSET: float = -12.0
const MAX_PITCH_OFFSET: float = 14.0

var camera: Camera3D
var terrain_ref: CampaignTerrain

var focus_xz: Vector2 = Vector2(-30.0, 2.0)
var target_focus_xz: Vector2 = Vector2(-30.0, 2.0)
var yaw_rad: float = 0.0
var target_yaw_rad: float = 0.0
var pitch_offset_deg: float = 0.0
var target_pitch_offset_deg: float = 0.0
var distance: float = 54.0
var target_distance: float = 54.0
var input_enabled: bool = true

var _clamp_x: float = 122.0
var _clamp_z: float = 88.0
var _is_rotating: bool = false
var _rotate_drag_dist: float = 0.0
var _lmb_held: bool = false
var _mmb_held: bool = false


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "CampaignCamera3D"
	camera.fov = 44.0
	camera.near = 0.6
	camera.far = 650.0
	camera.current = true
	add_child(camera)
	_apply_transform(1.0)


func configure_bounds(terrain: CampaignTerrain) -> void:
	terrain_ref = terrain
	if terrain != null:
		_clamp_x = maxf(40.0, terrain.half_x - 12.0)
		_clamp_z = maxf(30.0, terrain.half_z - 12.0)


func reset_to(start_xz: Vector2, start_dist: float = 54.0, start_yaw: float = 0.0, start_pitch_offset: float = 0.0) -> void:
	focus_xz = _clamp_xz(start_xz)
	target_focus_xz = focus_xz
	distance = clampf(start_dist, MIN_DISTANCE, MAX_DISTANCE)
	target_distance = distance
	yaw_rad = start_yaw
	target_yaw_rad = start_yaw
	pitch_offset_deg = clampf(start_pitch_offset, MIN_PITCH_OFFSET, MAX_PITCH_OFFSET)
	target_pitch_offset_deg = pitch_offset_deg
	_apply_transform(1.0)


func snap_focus_to(world_xz: Vector2) -> void:
	focus_xz = _clamp_xz(world_xz)
	target_focus_xz = focus_xz
	_apply_transform(1.0)


func focus_on(world_xz: Vector2) -> void:
	target_focus_xz = _clamp_xz(world_xz)


func was_lmb_rotate_drag() -> bool:
	return _rotate_drag_dist >= 8.0


func _input(event: InputEvent) -> void:
	# Always capture mouse button release even if cursor ended over a HUD control,
	# so camera rotation can never get stuck on.
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_lmb_held = false
				_is_rotating = _lmb_held or _mmb_held
			elif mb.button_index == MOUSE_BUTTON_MIDDLE:
				_mmb_held = false
				_is_rotating = _lmb_held or _mmb_held


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		_is_rotating = false
		_lmb_held = false
		_mmb_held = false
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			target_distance = clampf(target_distance * 0.87, MIN_DISTANCE, MAX_DISTANCE)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			target_distance = clampf(target_distance * 1.14, MIN_DISTANCE, MAX_DISTANCE)
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_lmb_held = true
			_rotate_drag_dist = 0.0
			_is_rotating = true
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and mb.pressed:
			_mmb_held = true
			_rotate_drag_dist = 0.0
			_is_rotating = true
	elif event is InputEventMouseMotion and _is_rotating:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_rotate_drag_dist += mm.relative.length()
		target_yaw_rad -= mm.relative.x * 0.0058
		target_pitch_offset_deg = clampf(target_pitch_offset_deg + mm.relative.y * 0.12, MIN_PITCH_OFFSET, MAX_PITCH_OFFSET)


func _process(delta: float) -> void:
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	var can_kb: bool = input_enabled and not (focus_owner is LineEdit or focus_owner is TextEdit)
	if not input_enabled:
		_is_rotating = false
		_lmb_held = false
		_mmb_held = false
	elif _is_rotating:
		if _lmb_held and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_lmb_held = false
		if _mmb_held and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
			_mmb_held = false
		_is_rotating = _lmb_held or _mmb_held

	var pan_input: Vector2 = Vector2.ZERO
	if can_kb:
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			pan_input.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			pan_input.y += 1.0
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			pan_input.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			pan_input.x += 1.0
		if Input.is_physical_key_pressed(KEY_Q):
			target_yaw_rad += 1.45 * delta
		if Input.is_physical_key_pressed(KEY_E):
			target_yaw_rad -= 1.45 * delta

	if pan_input.length_squared() > 0.001:
		pan_input = pan_input.normalized()
		var forward_2d: Vector2 = Vector2(-sin(yaw_rad), -cos(yaw_rad))
		var right_2d: Vector2 = Vector2(cos(yaw_rad), -sin(yaw_rad))
		var world_pan: Vector2 = right_2d * pan_input.x + forward_2d * (-pan_input.y)
		var zoom_t: float = clampf((distance - MIN_DISTANCE) / (MAX_DISTANCE - MIN_DISTANCE), 0.0, 1.0)
		var pan_speed: float = lerpf(34.0, 118.0, zoom_t)
		target_focus_xz = _clamp_xz(target_focus_xz + world_pan * pan_speed * delta)

	_apply_transform(minf(1.0, delta * 9.5))


func _apply_transform(weight: float) -> void:
	focus_xz = focus_xz.lerp(target_focus_xz, weight)
	distance = lerpf(distance, target_distance, weight)
	yaw_rad = lerpf(yaw_rad, target_yaw_rad, weight)
	pitch_offset_deg = lerpf(pitch_offset_deg, target_pitch_offset_deg, weight)

	var ground_y: float = 1.5
	if terrain_ref != null:
		ground_y = maxf(0.0, terrain_ref.get_height(focus_xz.x, focus_xz.y))
	var focus_3d: Vector3 = Vector3(focus_xz.x, ground_y, focus_xz.y)

	var zoom_t: float = clampf((distance - MIN_DISTANCE) / (MAX_DISTANCE - MIN_DISTANCE), 0.0, 1.0)
	var base_pitch: float = lerpf(36.0, 62.0, zoom_t)
	var pitch_deg: float = clampf(base_pitch + pitch_offset_deg, 24.0, 74.0)
	var pitch_rad: float = deg_to_rad(pitch_deg)

	var horiz: float = cos(pitch_rad) * distance
	var vert: float = sin(pitch_rad) * distance
	var cam_offset: Vector3 = Vector3(sin(yaw_rad) * horiz, vert, cos(yaw_rad) * horiz)

	global_position = focus_3d
	if camera != null:
		camera.global_position = focus_3d + cam_offset
		camera.look_at(focus_3d + Vector3(0.0, 1.0, 0.0), Vector3.UP)


func screen_to_ground(screen_pos: Vector2) -> Dictionary:
	if camera == null:
		return {"hit": false, "pos": Vector3.ZERO}

	var ray_orig: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(screen_pos)

	if terrain_ref == null:
		if absf(ray_dir.y) < 0.0001:
			return {"hit": false, "pos": Vector3.ZERO}
		var t_flat: float = -ray_orig.y / ray_dir.y
		if t_flat < 0.0:
			return {"hit": false, "pos": Vector3.ZERO}
		return {"hit": true, "pos": ray_orig + ray_dir * t_flat}

	var prev_t: float = 1.0
	var step_t: float = 2.6
	var max_t: float = 420.0
	var prev_above: bool = true
	var t: float = prev_t
	while t <= max_t:
		var p: Vector3 = ray_orig + ray_dir * t
		var gh: float = maxf(0.0, terrain_ref.get_height(p.x, p.z))
		var is_above: bool = p.y >= gh
		if not is_above and prev_above:
			var lo: float = prev_t
			var hi: float = t
			for _i in range(7):
				var mid: float = 0.5 * (lo + hi)
				var mp: Vector3 = ray_orig + ray_dir * mid
				if mp.y >= maxf(0.0, terrain_ref.get_height(mp.x, mp.z)):
					lo = mid
				else:
					hi = mid
			var hit_p: Vector3 = ray_orig + ray_dir * hi
			hit_p.y = maxf(0.0, terrain_ref.get_height(hit_p.x, hit_p.z))
			return {"hit": true, "pos": hit_p}
		prev_above = is_above
		prev_t = t
		t += step_t

	return {"hit": false, "pos": Vector3.ZERO}


func _clamp_xz(v: Vector2) -> Vector2:
	return Vector2(clampf(v.x, -_clamp_x, _clamp_x), clampf(v.y, -_clamp_z, _clamp_z))
