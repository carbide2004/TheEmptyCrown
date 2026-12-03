class_name RTSCamera
extends Node3D
## Total War style RTS camera rig over sloped 3D terrain.
## Supports WASD/Arrow pan relative to yaw, mouse wheel smooth zoom & pitch curve,
## middle-mouse drag or Q/E yaw rotation, and accurate terrain raycasting.

const MIN_DISTANCE: float = 15.0
const MAX_DISTANCE: float = 68.0
const CLAMP_LIMIT: float = 64.0

var camera: Camera3D
var terrain_ref: TerrainHeightField

var focus_xz: Vector2 = Vector2(0.0, 22.0)
var target_focus_xz: Vector2 = Vector2(0.0, 22.0)
var yaw_rad: float = 0.0
var target_yaw_rad: float = 0.0
var distance: float = 38.0
var target_distance: float = 38.0
var input_enabled: bool = true

var _is_rotating_mmb: bool = false
var _focus_y: float = 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "MainCamera3D"
	camera.fov = 44.0
	camera.near = 0.4
	camera.far = 360.0
	camera.current = true
	add_child(camera)
	_apply_camera_transform(1.0)


func reset_to_overview(start_xz: Vector2 = Vector2(0.0, 20.0), start_dist: float = 39.0, start_yaw: float = 0.0) -> void:
	focus_xz = start_xz
	target_focus_xz = start_xz
	distance = clampf(start_dist, MIN_DISTANCE, MAX_DISTANCE)
	target_distance = distance
	yaw_rad = start_yaw
	target_yaw_rad = start_yaw
	_apply_camera_transform(1.0)


func focus_on(world_xz: Vector2) -> void:
	target_focus_xz = Vector2(
		clampf(world_xz.x, -CLAMP_LIMIT, CLAMP_LIMIT),
		clampf(world_xz.y, -CLAMP_LIMIT, CLAMP_LIMIT)
	)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_is_rotating_mmb = false


func cancel_mouse_drag() -> void:
	_is_rotating_mmb = false


func _input(event: InputEvent) -> void:
	if not _is_rotating_mmb:
		return
	if not input_enabled:
		_is_rotating_mmb = false
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE and not mb.pressed:
			_is_rotating_mmb = false
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		target_yaw_rad -= mm.relative.x * 0.0055


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		_is_rotating_mmb = false
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			target_distance = clampf(target_distance * 0.88, MIN_DISTANCE, MAX_DISTANCE)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			target_distance = clampf(target_distance * 1.13, MIN_DISTANCE, MAX_DISTANCE)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_rotating_mmb = mb.pressed


func _process(delta: float) -> void:
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	var can_kb_pan: bool = input_enabled and not (focus_owner is LineEdit or focus_owner is TextEdit)
	if not input_enabled:
		_is_rotating_mmb = false

	var pan_input: Vector2 = Vector2.ZERO
	if can_kb_pan:
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			pan_input.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			pan_input.y += 1.0
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			pan_input.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			pan_input.x += 1.0

		if Input.is_physical_key_pressed(KEY_Q):
			target_yaw_rad += 1.35 * delta
		if Input.is_physical_key_pressed(KEY_E):
			target_yaw_rad -= 1.35 * delta

	if pan_input.length_squared() > 0.001:
		pan_input = pan_input.normalized()
		# Rotate pan input by camera yaw so W always moves forward on screen
		var forward_2d: Vector2 = Vector2(-sin(yaw_rad), -cos(yaw_rad))
		var right_2d: Vector2 = Vector2(cos(yaw_rad), -sin(yaw_rad))
		var world_pan: Vector2 = right_2d * pan_input.x + forward_2d * (-pan_input.y)
		var pan_speed: float = lerpf(20.0, 56.0, (distance - MIN_DISTANCE) / (MAX_DISTANCE - MIN_DISTANCE))
		target_focus_xz += world_pan * pan_speed * delta
		target_focus_xz.x = clampf(target_focus_xz.x, -CLAMP_LIMIT, CLAMP_LIMIT)
		target_focus_xz.y = clampf(target_focus_xz.y, -CLAMP_LIMIT, CLAMP_LIMIT)

	_apply_camera_transform(minf(1.0, delta * 10.0))


func _apply_camera_transform(weight: float) -> void:
	focus_xz = focus_xz.lerp(target_focus_xz, weight)
	distance = lerpf(distance, target_distance, weight)
	yaw_rad = lerpf(yaw_rad, target_yaw_rad, weight)

	var ground_y: float = terrain_ref.get_height(focus_xz.x, focus_xz.y) if terrain_ref != null else 0.0
	_focus_y = ground_y if weight >= 0.99 else lerpf(_focus_y, ground_y, weight)
	var focus_3d: Vector3 = Vector3(focus_xz.x, _focus_y, focus_xz.y)

	# Pitch gets dramatically lower (32 deg) close up for 2.5D hero shots, steeper (54 deg) zoomed out
	var zoom_t: float = clampf((distance - MIN_DISTANCE) / (MAX_DISTANCE - MIN_DISTANCE), 0.0, 1.0)
	var pitch_deg: float = lerpf(31.0, 55.0, zoom_t)
	var pitch_rad: float = deg_to_rad(pitch_deg)

	var horiz: float = cos(pitch_rad) * distance
	var vert: float = sin(pitch_rad) * distance
	var cam_offset: Vector3 = Vector3(sin(yaw_rad) * horiz, vert, cos(yaw_rad) * horiz)

	global_position = focus_3d
	if camera != null:
		camera.global_position = focus_3d + cam_offset
		camera.look_at(focus_3d + Vector3(0.0, 0.8, 0.0), Vector3.UP)


func screen_to_ground(screen_pos: Vector2) -> Dictionary:
	if camera == null:
		return {"hit": false, "pos": Vector3.ZERO}
	var height_fn: Callable = terrain_ref.get_height if terrain_ref != null else Callable()
	return intersect_terrain_ray(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos), height_fn, 2.0, 260.0)


static func intersect_terrain_ray(
	ray_orig: Vector3, ray_dir: Vector3, height_fn: Callable,
	step_t: float, max_t: float, min_height: float = -INF
) -> Dictionary:
	## Ray march plus seven binary refinements; min_height lets map cameras pick sea level.
	if not height_fn.is_valid():
		if absf(ray_dir.y) < 0.0001:
			return {"hit": false, "pos": Vector3.ZERO}
		var t_flat: float = -ray_orig.y / ray_dir.y
		if t_flat < 0.0:
			return {"hit": false, "pos": Vector3.ZERO}
		return {"hit": true, "pos": ray_orig + ray_dir * t_flat}

	var prev_t: float = 1.0
	var prev_above: bool = true

	var t: float = prev_t
	while t <= max_t:
		var p: Vector3 = ray_orig + ray_dir * t
		var gh: float = maxf(min_height, float(height_fn.call(p.x, p.z)))
		var is_above: bool = p.y >= gh
		if not is_above and prev_above:
			# Binary search refinement between prev_t and t
			var lo: float = prev_t
			var hi: float = t
			for _iter in range(7):
				var mid: float = 0.5 * (lo + hi)
				var mp: Vector3 = ray_orig + ray_dir * mid
				if mp.y >= maxf(min_height, float(height_fn.call(mp.x, mp.z))):
					lo = mid
				else:
					hi = mid
			var hit_p: Vector3 = ray_orig + ray_dir * hi
			hit_p.y = maxf(min_height, float(height_fn.call(hit_p.x, hit_p.z)))
			return {"hit": true, "pos": hit_p}
		prev_above = is_above
		prev_t = t
		t += step_t

	return {"hit": false, "pos": Vector3.ZERO}


func get_camera_right_2d() -> Vector2:
	if camera == null:
		return Vector2.RIGHT
	var r: Vector3 = camera.global_transform.basis.x
	var v: Vector2 = Vector2(r.x, r.z)
	return v.normalized() if v.length_squared() > 0.0001 else Vector2.RIGHT
