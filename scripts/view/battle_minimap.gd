class_name BattleMinimap
extends PanelContainer
## Interactive Medieval Tactical Minimap for Calardia's 2.5D Battlefield.
## Renders a baked biome/elevation/forest/river/castle terrain map with live squad role markers,
## individual soldier silhouettes, order/waypoint lines, siege ladder & keep capture telemetry,
## and a live rotated RTS camera frustum overlay.
## Supports LMB click/drag camera jump and RMB (or Shift+RMB) direct tactical orders.

signal camera_focus_requested(world_xz: Vector2)
signal tactical_order_requested(world_xz: Vector2, shift_held: bool)

const MAP_DISPLAY_SIZE: float = 196.0
const TERRAIN_TEX_RES: int = 128
const WORLD_HALF: float = TerrainHeightField.HALF_SIZE # 75.0m -> 150m x 150m arena
const ALLIED_PRI_COLOR: Color = Color(0.28, 0.72, 0.68)
const ALLIED_SEC_COLOR: Color = Color(0.58, 0.92, 0.88)

var _world: BattleWorld = null
var _camera: RTSCamera = null
var _selected_ids: Array[int] = []
var _team_colors: Dictionary = {} # team -> {"pri": Color, "sec": Color}
var _terrain_tex: ImageTexture = null
var _collapsed: bool = false
var _last_redraw_ms: int = 0
var _last_sel_sig: int = -1

var _canvas: MinimapCanvas
var _lbl_title: Label
var _btn_collapse: Button
var _lbl_hint: Label


class MinimapCanvas extends Control:
	var owner_map: BattleMinimap = null
	var _lmb_dragging: bool = false

	func _input(event: InputEvent) -> void:
		if _lmb_dragging and event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				_lmb_dragging = false

	func _gui_input(event: InputEvent) -> void:
		if owner_map == null or owner_map._world == null:
			return
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_lmb_dragging = mb.pressed
				if mb.pressed:
					owner_map._emit_camera_focus(mb.position)
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				if mb.pressed:
					owner_map._emit_tactical_order(mb.position, mb.shift_pressed)
				accept_event()
		elif event is InputEventMouseMotion and _lmb_dragging:
			var mm: InputEventMouseMotion = event as InputEventMouseMotion
			owner_map._emit_camera_focus(mm.position)
			accept_event()

	func _draw() -> void:
		if owner_map != null:
			owner_map._draw_canvas(self)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 4, 6.0, 5.0))

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)

	# Compact header bar
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(header)

	_lbl_title = UITheme.make_label("战场小地图 (N)", 12, UITheme.GOLD)
	_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_lbl_title)

	_btn_collapse = UITheme.make_button("−", Vector2(22.0, 20.0), 12)
	_btn_collapse.tooltip_text = "折叠/展开小地图 (N)"
	_btn_collapse.pressed.connect(toggle_collapsed)
	header.add_child(_btn_collapse)

	# Interactive map canvas
	_canvas = MinimapCanvas.new()
	_canvas.owner_map = self
	_canvas.custom_minimum_size = Vector2(MAP_DISPLAY_SIZE, MAP_DISPLAY_SIZE)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.clip_contents = true
	vb.add_child(_canvas)

	# Subtle one-line interaction legend
	_lbl_hint = UITheme.make_label("左键移镜 · 右键行军/进攻", 10, UITheme.TEXT_DIM)
	_lbl_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_lbl_hint)


func toggle_collapsed() -> void:
	set_collapsed(not _collapsed)


func set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	if _canvas != null:
		_canvas._lmb_dragging = false
		_canvas.visible = not _collapsed
	if _lbl_hint != null:
		_lbl_hint.visible = not _collapsed
	if _btn_collapse != null:
		_btn_collapse.text = "+" if _collapsed else "−"
	reset_size()


func is_collapsed() -> bool:
	return _collapsed


func setup_for_battle(world: BattleWorld) -> void:
	_world = world
	_team_colors.clear()
	if _canvas != null:
		_canvas._lmb_dragging = false
	if world == null:
		_terrain_tex = null
		if _canvas != null:
			_canvas.queue_redraw()
		return

	# Resolve faction colors dynamically from DataRegistry
	for team_idx in [0, 1]:
		var fid: String = String(world.setup.team_factions.get(team_idx, "aurelia" if team_idx == 0 else "greystone"))
		var fdef: Dictionary = world.registry.get_faction(fid)
		var fallback_pri: Color = Color(0.75, 0.22, 0.22) if team_idx == 0 else Color(0.24, 0.56, 0.36)
		var fallback_sec: Color = UITheme.GOLD if team_idx == 0 else Color(0.78, 0.84, 0.80)
		var pri: Color = Color.from_string(String(fdef.get("primary_color", "")), fallback_pri)
		var sec: Color = Color.from_string(String(fdef.get("secondary_color", "")), fallback_sec)
		# Boost slightly if very dark so dots pop cleanly against dark forest/earth terrain
		pri = pri.lightened(0.14)
		_team_colors[team_idx] = {"pri": pri, "sec": sec}

	# Avoid identical colors in same-faction mirrors by tinting Team 1's outline/fill subtly
	var f0_id: String = String(world.setup.team_factions.get(0, ""))
	var f1_id: String = String(world.setup.team_factions.get(1, ""))
	if f0_id == f1_id:
		var c0: Dictionary = _team_colors[0] as Dictionary
		_team_colors[0] = {"pri": Color(0.46, 0.58, 0.70), "sec": UITheme.GOLD}
		_team_colors[1] = {"pri": Color(0.72, 0.28, 0.22), "sec": (c0["sec"] as Color)}

	_bake_terrain_texture(world)
	if _canvas != null:
		_canvas.queue_redraw()


func refresh(world: BattleWorld, camera: RTSCamera, selected_ids: Array[int]) -> void:
	_world = world
	_camera = camera
	_selected_ids = selected_ids
	if _collapsed or _canvas == null:
		return
	var now_ms: int = Time.get_ticks_msec()
	var sel_sig: int = selected_ids.hash()
	if sel_sig != _last_sel_sig or (now_ms - _last_redraw_ms) >= 55:
		_last_sel_sig = sel_sig
		_last_redraw_ms = now_ms
		_canvas.queue_redraw()


func world_to_map(world_xz: Vector2, map_size: Vector2 = Vector2(MAP_DISPLAY_SIZE, MAP_DISPLAY_SIZE)) -> Vector2:
	var u: float = clampf((world_xz.x + WORLD_HALF) / (WORLD_HALF * 2.0), 0.0, 1.0)
	var v: float = clampf((world_xz.y + WORLD_HALF) / (WORLD_HALF * 2.0), 0.0, 1.0)
	return Vector2(u * map_size.x, v * map_size.y)


func map_to_world(local_pos: Vector2, map_size: Vector2 = Vector2(MAP_DISPLAY_SIZE, MAP_DISPLAY_SIZE)) -> Vector2:
	var u: float = clampf(local_pos.x / maxf(1.0, map_size.x), 0.0, 1.0)
	var v: float = clampf(local_pos.y / maxf(1.0, map_size.y), 0.0, 1.0)
	return Vector2(
		lerpf(-WORLD_HALF, WORLD_HALF, u),
		lerpf(-WORLD_HALF, WORLD_HALF, v)
	)


func _emit_camera_focus(local_pos: Vector2) -> void:
	if _canvas == null:
		return
	var w_xz: Vector2 = map_to_world(local_pos, _canvas.size)
	camera_focus_requested.emit(w_xz)


func _emit_tactical_order(local_pos: Vector2, shift_held: bool) -> void:
	if _canvas == null:
		return
	var w_xz: Vector2 = map_to_world(local_pos, _canvas.size)
	tactical_order_requested.emit(w_xz, shift_held)


func _bake_terrain_texture(world: BattleWorld) -> void:
	var terrain: TerrainHeightField = world.terrain
	var siege: SiegeLayout = world.siege_layout
	var biome: String = terrain.params.biome if terrain.params != null else "temperate"

	var col_low: Color
	var col_mid: Color
	var col_high: Color
	var col_forest: Color
	var col_water: Color
	match biome:
		"highland":
			col_low = Color(0.24, 0.30, 0.22)
			col_mid = Color(0.36, 0.40, 0.31)
			col_high = Color(0.56, 0.55, 0.49)
			col_forest = Color(0.14, 0.23, 0.14)
			col_water = Color(0.21, 0.38, 0.48)
		"snow":
			col_low = Color(0.54, 0.59, 0.64)
			col_mid = Color(0.72, 0.77, 0.82)
			col_high = Color(0.88, 0.91, 0.94)
			col_forest = Color(0.22, 0.32, 0.28)
			col_water = Color(0.22, 0.40, 0.54)
		"steppe":
			col_low = Color(0.45, 0.39, 0.25)
			col_mid = Color(0.59, 0.50, 0.32)
			col_high = Color(0.72, 0.62, 0.43)
			col_forest = Color(0.28, 0.31, 0.17)
			col_water = Color(0.25, 0.43, 0.46)
		"desert":
			col_low = Color(0.62, 0.50, 0.32)
			col_mid = Color(0.76, 0.63, 0.41)
			col_high = Color(0.86, 0.75, 0.54)
			col_forest = Color(0.30, 0.40, 0.20)
			col_water = Color(0.22, 0.52, 0.54)
		_:
			col_low = Color(0.27, 0.36, 0.21)
			col_mid = Color(0.41, 0.47, 0.28)
			col_high = Color(0.60, 0.57, 0.40)
			col_forest = Color(0.16, 0.27, 0.14)
			col_water = Color(0.22, 0.42, 0.54)

	var img: Image = Image.create(TERRAIN_TEX_RES, TERRAIN_TEX_RES, false, Image.FORMAT_RGBA8)
	var span: float = WORLD_HALF * 2.0
	var light_dir: Vector3 = Vector3(-0.55, 0.72, -0.42).normalized()

	for py in range(TERRAIN_TEX_RES):
		var wz: float = -WORLD_HALF + (float(py) + 0.5) / float(TERRAIN_TEX_RES) * span
		for px in range(TERRAIN_TEX_RES):
			var wx: float = -WORLD_HALF + (float(px) + 0.5) / float(TERRAIN_TEX_RES) * span
			var h: float = terrain.get_baked_height(wx, wz)

			# Elevation color ramp
			var ht: float = clampf((h + 2.5) / 14.0, 0.0, 1.0)
			var c: Color = col_low.lerp(col_mid, clampf(ht * 2.0, 0.0, 1.0)) if ht < 0.5 else col_mid.lerp(col_high, clampf((ht - 0.5) * 2.0, 0.0, 1.0))

			# Directional hillshade for immediate ridge readability
			var n: Vector3 = terrain.get_normal(wx, wz)
			var shade: float = clampf(0.72 + n.dot(light_dir) * 0.42, 0.58, 1.20)
			c = Color(clampf(c.r * shade, 0.0, 1.0), clampf(c.g * shade, 0.0, 1.0), clampf(c.b * shade, 0.0, 1.0), 1.0)

			# Subtle topographic contour bands every 3.5m on field terrain
			if siege == null and h > -1.2:
				var frac_c: float = absf(fmod(h + 100.0, 3.5))
				if frac_c < 0.18:
					c = c.darkened(0.12)

			# Forest canopy patches
			var forest: float = terrain.get_forest_cover(wx, wz)
			if forest > 0.08:
				var f_mix: float = clampf(forest * 0.85, 0.0, 0.78)
				c = c.lerp(col_forest, f_mix)

			# River water ribbon
			if terrain.is_in_water(wx, wz):
				c = c.lerp(col_water, 0.86)

			# Siege castle footprint (walls, gatehouse, courtyard, inner stairs)
			if siege != null:
				if siege.is_on_rampart(Vector2(wx, wz)):
					c = Color(0.66, 0.62, 0.55)
				elif absf(wx - siege.gate_pos.x) <= siege.gate_half_width and wz >= siege.wall_back_z and wz <= siege.wall_front_z:
					c = Color(0.45, 0.40, 0.34) # Sealed fortified gatehouse
				elif (absf(wx) >= siege.side_wall_inner_x and absf(wx) <= siege.side_wall_outer_x and wz >= siege.rear_wall_back_z and wz <= siege.wall_front_z) \
					or (absf(wx) <= siege.side_wall_outer_x and wz >= siege.rear_wall_back_z and wz <= siege.rear_wall_front_z):
					c = Color(0.54, 0.50, 0.45) # Side & rear stone curtain walls
				elif siege.is_inside_courtyard(Vector2(wx, wz)):
					var on_stair: bool = (
						wz >= siege.ramp_inner_z and wz <= siege.wall_back_z
						and ((wx >= siege.west_ramp_x_min and wx <= siege.west_ramp_x_max)
						or (wx >= siege.east_ramp_x_min and wx <= siege.east_ramp_x_max))
					)
					c = Color(0.56, 0.52, 0.45) if on_stair else Color(0.36, 0.34, 0.30)

			# Soft parchment edge vignette
			var vx: float = absf(float(px) / float(TERRAIN_TEX_RES - 1) - 0.5) * 2.0
			var vy: float = absf(float(py) / float(TERRAIN_TEX_RES - 1) - 0.5) * 2.0
			var vig: float = clampf((maxf(vx, vy) - 0.82) / 0.18, 0.0, 1.0)
			if vig > 0.0:
				c = c.darkened(vig * 0.28)

			img.set_pixel(px, py, c)

	_terrain_tex = ImageTexture.create_from_image(img)


func _draw_canvas(c: Control) -> void:
	var sz: Vector2 = c.size
	if sz.x <= 2.0 or sz.y <= 2.0:
		return

	# 1. Baked terrain texture
	if _terrain_tex != null:
		c.draw_texture_rect(_terrain_tex, Rect2(Vector2.ZERO, sz), false)
	else:
		c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.16, 0.15, 0.12), true)

	if _world == null:
		return

	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)

	# 2. Siege dynamic overlay (ladders + Keep Flag capture zone)
	if _world.siege_layout != null:
		_draw_siege_overlay(c, sz, _world.siege_layout, pulse)
	elif _world.village_layout != null:
		var village: VillageLayout = _world.village_layout
		for house: Dictionary in village.houses:
			_draw_village_obstacle(c, sz, house["bounds"] as Rect2, Color("#937456"))
		for barricade: VillageLayout.Barricade in village.barricades:
			if not barricade.destroyed:
				_draw_village_obstacle(c, sz, barricade.bounds, Color("#d7ac61"))
		var center: Vector2 = world_to_map(village.goal, sz)
		c.draw_circle(center, village.radius * sz.x / (WORLD_HALF * 2.0), UITheme.GOLD, false, 1.6)
		c.draw_circle(center, 2.3, UITheme.GOLD)

	# 3. Active order / waypoint lines for selected player squads
	_draw_selected_orders(c, sz)

	# 4. Individual living soldiers (micro-dots showing real formation footprint)
	for sq in _world.squads:
		if sq.get_alive_count() <= 0:
			continue
		var tc: Dictionary = get_squad_marker_colors(sq)
		var dot_col: Color = (tc["pri"] as Color)
		dot_col.a = 0.55 if sq.order == SquadSim.Order.ROUTING else 0.85
		for s in sq.soldiers:
			if not s.alive or s.exited_map:
				continue
			var mp: Vector2 = world_to_map(s.pos, sz)
			c.draw_rect(Rect2(mp - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), dot_col, true)

	# 5. Squad role icons, selection rings, commander stars, and rout indicators
	for sq in _world.squads:
		if sq.get_alive_count() <= 0:
			continue
		_draw_squad_marker(c, sz, sq, pulse)

	# 6. Live RTS camera frustum trapezoid
	if _camera != null:
		_draw_camera_frustum(c, sz)

	# 7. Crisp inner ink frame + North compass badge
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.08, 0.07, 0.06, 0.9), false, 2.0)
	_draw_north_badge(c, sz)


func _draw_village_obstacle(c: Control, size: Vector2, footprint: Rect2, color: Color) -> void:
	var top_left: Vector2 = world_to_map(footprint.position, size)
	var bottom_right: Vector2 = world_to_map(footprint.end, size)
	c.draw_rect(Rect2(top_left, bottom_right - top_left).abs(), color)


func _draw_siege_overlay(c: Control, sz: Vector2, siege: SiegeLayout, pulse: float) -> void:
	# Assault ladders along the curtain wall
	for i in range(siege.ladder_xs.size()):
		var lx: float = siege.ladder_xs[i]
		var raised: bool = (i < siege.ladder_raised.size() and siege.ladder_raised[i])
		var p_bot: Vector2 = world_to_map(Vector2(lx, siege.ladder_approach_outer_z), sz)
		var p_top: Vector2 = world_to_map(Vector2(lx, siege.wall_front_z - 0.8), sz)
		var l_col: Color = Color(1.0, 0.86, 0.30, 0.95) if raised else Color(0.55, 0.42, 0.28, 0.85)
		c.draw_line(p_bot, p_top, l_col, 2.6 if raised else 1.8, true)

	if siege.is_gate_breached():
		c.draw_circle(world_to_map(siege.gate_pos, sz), 3.5, Color(0.55, 0.88, 0.52), true)
	if not siege.can_capture_keep():
		for i in range(siege.wall_objectives.size()):
			var post: Vector2 = world_to_map(siege.wall_objectives[i]["center"] as Vector2, sz)
			c.draw_circle(post, 4.5, UITheme.GOLD, false, 1.5)
		return

	# Courtyard Keep Flag capture circle
	var fp: Vector2 = world_to_map(siege.flag_pos, sz)
	var rad_px: float = (siege.capture_radius / (WORLD_HALF * 2.0)) * sz.x
	var zone_col: Color = Color(0.95, 0.78, 0.28, 0.35 + 0.25 * pulse) if siege.capture_contested else Color(0.88, 0.74, 0.32, 0.45)
	c.draw_arc(fp, rad_px, 0.0, TAU, 28, zone_col, 1.5, true)
	if siege.capture_progress > 0.01:
		var t0_c: Color = (_team_colors.get(0, {"pri": UITheme.GOLD}) as Dictionary)["pri"] as Color
		c.draw_arc(fp, rad_px - 1.5, -PI * 0.5, -PI * 0.5 + TAU * clampf(siege.capture_progress, 0.0, 1.0), 28, t0_c, 2.5, true)
	# Flag diamond marker
	var f_pts: PackedVector2Array = PackedVector2Array([
		fp + Vector2(0.0, -4.5),
		fp + Vector2(4.5, 0.0),
		fp + Vector2(0.0, 4.5),
		fp + Vector2(-4.5, 0.0),
	])
	c.draw_colored_polygon(f_pts, UITheme.GOLD)
	c.draw_polyline(PackedVector2Array([f_pts[0], f_pts[1], f_pts[2], f_pts[3], f_pts[0]]), Color(0.08, 0.06, 0.05), 1.2, true)


func _draw_selected_orders(c: Control, sz: Vector2) -> void:
	for sq_id in _selected_ids:
		var sq: SquadSim = _world.get_squad(sq_id)
		if not is_squad_selected(sq) or sq.get_fighting_count() <= 0:
			continue
		var cur_p: Vector2 = world_to_map(sq.get_centroid(), sz)
		if sq.order == SquadSim.Order.MOVE:
			var dst_p: Vector2 = world_to_map(sq.target_pos, sz)
			if cur_p.distance_to(dst_p) > 3.0:
				c.draw_line(cur_p, dst_p, GroundMarkerKit.COLOR_MOVE, 1.4, true)
				c.draw_arc(dst_p, 2.6, 0.0, TAU, 12, GroundMarkerKit.COLOR_MOVE, 1.2, true)
		elif sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE:
			var esq: SquadSim = _world.get_squad(sq.target_squad_id)
			if esq != null and esq.get_alive_count() > 0:
				var ep: Vector2 = world_to_map(esq.get_centroid(), sz)
				c.draw_line(cur_p, ep, GroundMarkerKit.COLOR_ATTACK, 1.4, true)
		# Shift waypoint chain preview
		if not sq.order_queue.is_empty():
			var prev_p: Vector2 = cur_p
			if sq.order == SquadSim.Order.MOVE:
				prev_p = world_to_map(sq.target_pos, sz)
			elif sq.order == SquadSim.Order.ATTACK_SQUAD or sq.order == SquadSim.Order.CHARGE:
				var cur_tgt: SquadSim = _world.get_squad(sq.target_squad_id)
				if cur_tgt != null and cur_tgt.get_alive_count() > 0:
					prev_p = world_to_map(cur_tgt.get_centroid(), sz)
			for wp_var in sq.order_queue:
				var wp: Dictionary = wp_var as Dictionary
				var kind: String = String(wp.get("type", "move"))
				var next_w: Vector2 = wp.get("pos", Vector2.ZERO) as Vector2
				if kind == "attack":
					var tsq: SquadSim = _world.get_squad(int(wp.get("target_squad_id", -1)))
					if tsq == null or tsq.get_alive_count() <= 0:
						continue
					next_w = tsq.get_centroid()
				var next_p: Vector2 = world_to_map(next_w, sz)
				# Queued legs: dashed, same ink colours as the ground route markers.
				var leg_col: Color = GroundMarkerKit.COLOR_ATTACK if kind == "attack" else GroundMarkerKit.COLOR_MOVE
				c.draw_dashed_line(prev_p, next_p, leg_col, 1.2, 3.0, true, true)
				if kind != "attack":
					c.draw_arc(next_p, 2.4, 0.0, TAU, 12, leg_col, 1.1, true)
				prev_p = next_p


func is_squad_selected(sq: SquadSim) -> bool:
	return sq != null and sq.team == 0 and not sq.is_allied_ai and _selected_ids.has(sq.id)


func get_squad_marker_colors(sq: SquadSim) -> Dictionary:
	if sq != null and sq.team == 0 and sq.is_allied_ai:
		return {"pri": ALLIED_PRI_COLOR, "sec": ALLIED_SEC_COLOR}
	return _team_colors.get(sq.team if sq != null else 0, {"pri": Color.WHITE, "sec": UITheme.GOLD}) as Dictionary


func _draw_squad_marker(c: Control, sz: Vector2, sq: SquadSim, pulse: float) -> void:
	var mp: Vector2 = world_to_map(sq.get_centroid(), sz)
	var tc: Dictionary = get_squad_marker_colors(sq)
	var pri: Color = tc["pri"] as Color
	var sec: Color = tc["sec"] as Color
	var is_sel: bool = is_squad_selected(sq)
	var is_routing: bool = (sq.order == SquadSim.Order.ROUTING)

	if is_sel:
		c.draw_arc(mp, 6.8 + pulse * 1.1, 0.0, TAU, 16, Color(1.0, 0.88, 0.36, 0.95), 1.6, true)

	if is_routing:
		var rout_col: Color = Color(0.96, 0.94, 0.90, 0.45 + 0.55 * pulse)
		c.draw_circle(mp, 4.0, rout_col)
		c.draw_arc(mp, 4.5, 0.0, TAU, 12, Color(0.10, 0.08, 0.08, 0.9), 1.2, true)
		return

	var role: String = String(sq.unit_def.get("role", "shield_infantry"))
	var outline: Color = Color(0.08, 0.07, 0.06, 0.95)
	if is_sel:
		outline = Color(1.0, 0.92, 0.50, 1.0)

	if role == "heavy_cavalry" or role == "horse_archer":
		# Diamond cavalry badge
		var r: float = 4.6
		var pts: PackedVector2Array = PackedVector2Array([
			mp + Vector2(0.0, -r),
			mp + Vector2(r, 0.0),
			mp + Vector2(0.0, r),
			mp + Vector2(-r, 0.0),
		])
		c.draw_colored_polygon(pts, pri)
		c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), outline, 1.4, true)
		if role == "horse_archer":
			c.draw_circle(mp, 1.5, sec)
		else:
			c.draw_line(mp + Vector2(-2.2, 2.2), mp + Vector2(2.2, -2.2), sec, 1.2, true)
	elif role == "archer" or role == "crossbowman":
		# Crisp upward/facing triangle for ranged squads
		var r2: float = 4.4
		var tri: PackedVector2Array = PackedVector2Array([
			mp + Vector2(0.0, -r2),
			mp + Vector2(r2 * 0.92, r2 * 0.78),
			mp + Vector2(-r2 * 0.92, r2 * 0.78),
		])
		c.draw_colored_polygon(tri, pri)
		c.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), outline, 1.3, true)
	elif role == "pikeman":
		# Tall spearhead chevron for anti-cavalry pikes
		var pts_p: PackedVector2Array = PackedVector2Array([
			mp + Vector2(0.0, -5.2),
			mp + Vector2(3.6, 3.8),
			mp + Vector2(0.0, 1.8),
			mp + Vector2(-3.6, 3.8),
		])
		c.draw_colored_polygon(pts_p, pri)
		c.draw_polyline(PackedVector2Array([pts_p[0], pts_p[1], pts_p[2], pts_p[3], pts_p[0]]), outline, 1.3, true)
	else:
		# Shield / line infantry oriented block
		var face: Vector2 = sq.target_facing.normalized() if sq.target_facing.length_squared() > 0.001 else Vector2(0.0, -1.0)
		var right: Vector2 = Vector2(-face.y, face.x)
		var hw: float = 4.5
		var hd: float = 2.8
		var quad: PackedVector2Array = PackedVector2Array([
			mp - right * hw - face * hd,
			mp + right * hw - face * hd,
			mp + right * hw + face * hd,
			mp - right * hw + face * hd,
		])
		c.draw_colored_polygon(quad, pri)
		c.draw_polyline(PackedVector2Array([quad[0], quad[1], quad[2], quad[3], quad[0]]), outline, 1.3, true)

	# Melee clash indicator
	if sq.engaged_in_melee:
		c.draw_circle(mp, 1.8, Color(1.0, 0.65, 0.20, 0.65 + 0.35 * pulse))

	# Commander gold crown pip
	if sq.is_commander_squad and sq.has_living_commander():
		c.draw_circle(mp + Vector2(0.0, -6.2), 2.1, UITheme.GOLD)
		c.draw_arc(mp + Vector2(0.0, -6.2), 2.3, 0.0, TAU, 10, Color(0.08, 0.06, 0.05), 1.0, true)


func _draw_camera_frustum(c: Control, sz: Vector2) -> void:
	if _camera.camera == null:
		return
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return

	var screen_corners: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(vp_size.x, 0.0),
		Vector2(vp_size.x, vp_size.y),
		Vector2(0.0, vp_size.y),
	]
	var ground_y: float = _world.terrain.get_baked_height(_camera.focus_xz.x, _camera.focus_xz.y) if _world != null else 0.0
	var poly: PackedVector2Array = PackedVector2Array()
	for sc in screen_corners:
		var pt_xz: Vector2 = _project_corner_to_plane(sc, ground_y)
		var u_raw: float = (pt_xz.x + WORLD_HALF) / (WORLD_HALF * 2.0)
		var v_raw: float = (pt_xz.y + WORLD_HALF) / (WORLD_HALF * 2.0)
		poly.append(Vector2(u_raw * sz.x, v_raw * sz.y))

	if poly.size() == 4:
		var loop: PackedVector2Array = PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[0]])
		c.draw_polyline(loop, Color(0.98, 0.94, 0.80, 0.88), 1.5, true)

	# Focus crosshair dot
	var f_mp: Vector2 = world_to_map(_camera.focus_xz, sz)
	c.draw_circle(f_mp, 2.0, Color(0.98, 0.94, 0.80, 0.85))


func _project_corner_to_plane(screen_pos: Vector2, plane_y: float) -> Vector2:
	var orig: Vector3 = _camera.camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.camera.project_ray_normal(screen_pos)
	# Clamp near-horizontal/upward sky rays to a reasonable horizon reach so the frustum box never explodes
	if dir.y < -0.06:
		var t: float = clampf((plane_y - orig.y) / dir.y, 1.0, 145.0)
		var hit: Vector3 = orig + dir * t
		return Vector2(hit.x, hit.z)
	var horiz: Vector2 = Vector2(dir.x, dir.z)
	if horiz.length_squared() < 0.0001:
		return _camera.focus_xz
	horiz = horiz.normalized()
	return _camera.focus_xz + horiz * 52.0


func _draw_north_badge(c: Control, sz: Vector2) -> void:
	# Small top-right compass arrow inside canvas showing North (-Z)
	var cx: float = sz.x - 11.0
	var cy: float = 11.0
	c.draw_circle(Vector2(cx, cy), 7.5, Color(0.10, 0.09, 0.08, 0.72))
	var arrow: PackedVector2Array = PackedVector2Array([
		Vector2(cx, cy - 5.2),
		Vector2(cx + 3.2, cy + 3.6),
		Vector2(cx, cy + 1.4),
		Vector2(cx - 3.2, cy + 3.6),
	])
	c.draw_colored_polygon(arrow, UITheme.GOLD)
