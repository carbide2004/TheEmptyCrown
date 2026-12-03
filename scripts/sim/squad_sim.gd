class_name SquadSim
extends RefCounted
## Pure simulation state for a tactical formation squad.
## Supports Total War-style orders, adjustable columns, formations (rect/wedge), bracing, and morale.

enum Order {
	HOLD,
	MOVE,
	ATTACK_SQUAD,
	CHARGE,
	ROUTING,
}

var id: int = 0
var team: int = 0
var unit_id: String = ""
var unit_def: Dictionary = {}
var formation_id: String = "line"
var formation_def: Dictionary = {}

var order: Order = Order.HOLD
var target_pos: Vector2 = Vector2.ZERO
var target_facing: Vector2 = Vector2(0.0, -1.0)
var target_squad_id: int = -1
var focus_target_squad_id: int = -1 # Optional ranged/thrown priority target while holding or moving
var pending_ladder_engine_id: int = -1 # Explicit siege ladder-climb intent; cleared on any stop or re-order
var pursue_routing: bool = false
var order_queue: Array[Dictionary] = [] # Shift+RMB Total War waypoint queue (max 10)
var columns: int = 8

# Pure sim-layer reachability refs bound by BattleWorld so preview and sim share identical slot projection
var _terrain_ref: TerrainHeightField = null
var _siege_ref: SiegeLayout = null

var morale: float = 80.0
var morale_max: float = 100.0
var is_commander_squad: bool = false
var is_hero_squad: bool = false
var hero_id: String = ""
var is_allied_ai: bool = false
var owner_party_id: String = ""
var commander_aura_bonus: float = 12.0
var start_hp_ratio: float = 1.0

var hold_buff_timer: float = 0.0
var charge_buff_timer: float = 0.0
var fire_at_will: bool = true

var soldiers: Array[SoldierSim] = []
var initial_count: int = 0

# Dynamic morale & rally trackers
var recent_casualties: float = 0.0
var flank_pressure: float = 0.0
var rear_pressure: float = 0.0
var shock_penalty: float = 0.0
var rout_triggered: bool = false
var shattered: bool = false
var rout_count: int = 0
var rout_elapsed: float = 0.0
var rally_count: int = 0

# Cached per-step metrics
var cached_centroid: Vector2 = Vector2.ZERO
var cached_alive_count: int = 0
var cached_unengaged_count: int = 0
var cached_avg_speed: float = 0.0
var cached_avg_stamina: float = 100.0
var engaged_in_melee: bool = false


func setup(
	p_id: int,
	p_team: int,
	p_unit_id: String,
	p_unit_def: Dictionary,
	p_formation_id: String,
	p_formation_def: Dictionary,
	p_count: int,
	p_pos: Vector2,
	p_facing: Vector2,
	p_is_commander: bool,
	start_soldier_id: int,
	rng: RandomNumberGenerator
) -> int:
	id = p_id
	team = p_team
	unit_id = p_unit_id
	unit_def = p_unit_def
	formation_id = p_formation_id
	formation_def = p_formation_def
	target_pos = p_pos
	target_facing = p_facing.normalized() if p_facing.length_squared() > 0.0001 else Vector2(0.0, -1.0)
	focus_target_squad_id = -1
	pending_ladder_engine_id = -1
	is_commander_squad = p_is_commander
	is_hero_squad = bool(unit_def.get("is_hero", false))
	hero_id = String(unit_def.get("hero_id", ""))
	commander_aura_bonus = float(unit_def.get("commander_aura_bonus", 12.0))
	order = Order.HOLD
	pursue_routing = false
	shattered = false
	rout_count = 0
	rout_elapsed = 0.0
	rally_count = 0
	rout_triggered = false
	cached_avg_stamina = 100.0

	var def_cols: int = int(formation_def.get("default_columns", 8))
	columns = 1 if is_hero_squad else clampi(def_cols, 2, maxi(2, p_count))
	morale = clampf(float(unit_def.get("morale_base", 75.0)) + (10.0 if is_commander_squad else 0.0), 20.0, 100.0)
	morale_max = 100.0
	initial_count = p_count
	soldiers.clear()

	var is_unit_mounted: bool = bool(unit_def.get("mounted", false))
	var slots: Array[Vector2] = compute_formation_slots(target_pos, target_facing, columns, formation_def, p_count)
	var base_hp: float = float(unit_def.get("hp", 100.0))
	var base_ammo: int = int(unit_def.get("ammo", 0))
	var base_thrown: int = int(unit_def.get("thrown_ammo", 0))
	var next_id: int = start_soldier_id

	for i in range(p_count):
		var s: SoldierSim = SoldierSim.new()
		s.id = next_id
		next_id += 1
		s.squad_id = id
		s.team = team
		s.slot_index = i
		s.is_commander = is_commander_squad and (i == 0)
		s.is_hero = is_hero_squad
		s.mounted = is_unit_mounted
		s.max_hp = base_hp if is_hero_squad else (base_hp * (1.8 if s.is_commander else 1.0))
		s.hp = maxf(1.0, s.max_hp * clampf(start_hp_ratio, 0.10, 1.0)) if is_hero_squad else s.max_hp
		s.stamina = 100.0
		s.recent_fire_timer = 0.0
		s.ammo = base_ammo
		s.thrown_ammo = base_thrown
		s.pos = slots[i] if i < slots.size() else target_pos
		s.target_slot = s.pos
		s.facing = target_facing
		s.anim_phase = rng.randf_range(0.0, TAU)
		s.attack_timer = rng.randf_range(0.0, 0.45)
		s.thrown_timer = s.attack_timer if (base_thrown > 0 and base_ammo > 0) else (rng.randf_range(0.0, 0.45) if base_thrown > 0 else 0.0)
		s.death_fall_dir = 1.0 if rng.randf() >= 0.5 else -1.0
		soldiers.append(s)

	refresh_cache()
	return next_id


func set_formation(new_form_id: String, new_form_def: Dictionary, preserve_columns: bool = false) -> void:
	formation_id = new_form_id
	formation_def = new_form_def
	if is_hero_squad:
		columns = 1
	elif not preserve_columns:
		var def_cols: int = int(formation_def.get("default_columns", 8))
		var alive_n: int = maxi(2, get_alive_count())
		columns = clampi(def_cols, 2, alive_n)
	assign_slots_to_soldiers()


func bind_reachability(terrain: TerrainHeightField, siege: SiegeLayout) -> void:
	_terrain_ref = terrain
	_siege_ref = siege


func issue_move(pos: Vector2, facing: Vector2, custom_columns: int = -1, clear_queue: bool = true) -> void:
	if order == Order.ROUTING:
		return
	if clear_queue:
		order_queue.clear()
	pending_ladder_engine_id = -1
	target_pos = pos
	if facing.length_squared() > 0.0001:
		target_facing = facing.normalized()
	if is_hero_squad:
		columns = 1
	elif custom_columns > 0:
		var alive_n: int = maxi(2, get_alive_count())
		columns = clampi(custom_columns, 2, alive_n)
	target_squad_id = -1
	pursue_routing = false
	order = Order.MOVE
	assign_slots_to_soldiers()


func issue_attack(enemy_squad_id: int, charge: bool = false, allow_pursue_routing: bool = false, clear_queue: bool = true) -> void:
	if order == Order.ROUTING:
		return
	if clear_queue:
		order_queue.clear()
	pending_ladder_engine_id = -1
	target_squad_id = enemy_squad_id
	pursue_routing = allow_pursue_routing
	order = Order.CHARGE if charge else Order.ATTACK_SQUAD


func issue_hold() -> void:
	if order == Order.ROUTING:
		return
	order_queue.clear()
	pending_ladder_engine_id = -1
	target_pos = get_centroid()
	target_squad_id = -1
	pursue_routing = false
	order = Order.HOLD
	assign_slots_to_soldiers()


func clear_order_queue() -> void:
	order_queue.clear()
	pending_ladder_engine_id = -1


func set_focus_target(enemy_squad_id: int) -> void:
	## Assigns a priority ranged/thrown target without changing movement/hold orders.
	focus_target_squad_id = enemy_squad_id


func get_last_planned_pos() -> Vector2:
	for i in range(order_queue.size() - 1, -1, -1):
		var item: Dictionary = order_queue[i]
		if String(item.get("type", "")) == "move":
			return item["pos"] as Vector2
	if order == Order.MOVE:
		return target_pos
	return get_centroid()


func queue_move(pos: Vector2, facing: Vector2 = Vector2.ZERO, custom_columns: int = -1) -> void:
	if order == Order.ROUTING:
		return
	var prev_pos: Vector2 = get_last_planned_pos()
	var use_face: Vector2 = facing
	if use_face.length_squared() <= 0.0001:
		var d: Vector2 = pos - prev_pos
		use_face = d.normalized() if d.length_squared() > 0.01 else target_facing
	if order == Order.HOLD and order_queue.is_empty():
		issue_move(pos, use_face, custom_columns, true)
		return
	if order_queue.size() >= 10:
		return
	order_queue.append({
		"type": "move",
		"pos": pos,
		"facing": use_face.normalized(),
		"cols": custom_columns,
	})


func queue_attack(enemy_squad_id: int, charge: bool = false, allow_pursue_routing: bool = false) -> void:
	if order == Order.ROUTING:
		return
	if order == Order.HOLD and order_queue.is_empty():
		issue_attack(enemy_squad_id, charge, allow_pursue_routing, true)
		return
	if order_queue.size() >= 10:
		return
	order_queue.append({
		"type": "attack",
		"target_squad_id": enemy_squad_id,
		"charge": charge,
		"pursue_routing": allow_pursue_routing,
	})


func pop_next_queued_order() -> Dictionary:
	if order_queue.is_empty():
		return {}
	var next_item: Dictionary = order_queue[0]
	order_queue.remove_at(0)
	return next_item


func assign_slots_to_soldiers() -> void:
	var active_soldiers: Array[SoldierSim] = []
	for s in soldiers:
		if s.alive and not s.routing and not s.exited_map:
			active_soldiers.append(s)
	if active_soldiers.is_empty():
		return
	var slots: Array[Vector2] = compute_formation_slots(target_pos, target_facing, columns, formation_def, active_soldiers.size())
	for i in range(active_soldiers.size()):
		active_soldiers[i].slot_index = i
		active_soldiers[i].target_slot = slots[i]


func compute_formation_slots(
	center: Vector2 = Vector2.INF,
	facing: Vector2 = Vector2.INF,
	cols: int = -1,
	form_def: Dictionary = {},
	slot_count: int = -1
) -> Array[Vector2]:
	var use_center: Vector2 = target_pos if center == Vector2.INF else center
	var use_facing: Vector2 = target_facing if facing == Vector2.INF else facing
	var use_cols: int = columns if cols <= 0 else cols
	var use_form: Dictionary = formation_def if form_def.is_empty() else form_def
	var use_count: int = get_alive_count() if slot_count < 0 else slot_count
	return compute_reachable_slots(use_center, use_facing, use_cols, use_form, use_count, is_mounted(), _terrain_ref, _siege_ref)


static func compute_reachable_slots(
	center: Vector2,
	facing: Vector2,
	cols: int,
	form_def: Dictionary,
	slot_count: int,
	mounted: bool,
	terrain: TerrainHeightField = null,
	siege_layout: SiegeLayout = null
) -> Array[Vector2]:
	## Single-source-of-truth reachable formation slot projection shared between
	## drag preview (FormationGizmoView) and tactical movement (BattleWorld / SquadSim).
	var safe_center: Vector2 = center
	if terrain != null:
		safe_center = terrain.clamp_position(safe_center, 2.5)
	if siege_layout != null:
		safe_center = siege_layout.clamp_order_anchor(safe_center, mounted)

	var slots: Array[Vector2] = compute_slots_static(safe_center, facing, cols, form_def, slot_count, mounted)
	if slots.is_empty():
		return slots

	# 1. Shift formation footprint rigidly inside playable map border whenever it overflows an edge,
	# so outer ranks keep real separation instead of piling onto the exact border line.
	if terrain != null:
		var lim: float = maxf(4.0, TerrainHeightField.HALF_SIZE - 2.5)
		var min_x: float = INF
		var max_x: float = -INF
		var min_z: float = INF
		var max_z: float = -INF
		for p in slots:
			min_x = minf(min_x, p.x)
			max_x = maxf(max_x, p.x)
			min_z = minf(min_z, p.y)
			max_z = maxf(max_z, p.y)
		var shift_x: float = 0.0
		var shift_z: float = 0.0
		if (max_x - min_x) <= lim * 2.0:
			if min_x < -lim:
				shift_x = -lim - min_x
			elif max_x > lim:
				shift_x = lim - max_x
		if (max_z - min_z) <= lim * 2.0:
			if min_z < -lim:
				shift_z = -lim - min_z
			elif max_z > lim:
				shift_z = lim - max_z
		if shift_x != 0.0 or shift_z != 0.0:
			var delta_v: Vector2 = Vector2(shift_x, shift_z)
			safe_center = terrain.clamp_position(safe_center + delta_v, 2.5)
			for i in range(slots.size()):
				slots[i] = terrain.clamp_position(slots[i] + delta_v, 2.5)
		else:
			for i in range(slots.size()):
				slots[i] = terrain.clamp_position(slots[i], 2.5)

	# 2. Project slots cleanly against solid siege walls/ramps using zone-safe containment
	if siege_layout != null:
		var wall_anchor: Vector2 = siege_layout.clamp_order_anchor(safe_center, mounted)
		for i in range(slots.size()):
			var projected: Vector2 = siege_layout.project_formation_slot(wall_anchor, slots[i], mounted)
			if terrain != null:
				projected = terrain.clamp_position(projected, 2.5)
			slots[i] = projected

	return slots


static func compute_slots_static(
	center: Vector2,
	facing: Vector2,
	cols: int,
	form_def: Dictionary,
	slot_count: int,
	mounted: bool
) -> Array[Vector2]:
	var slots: Array[Vector2] = []
	if slot_count <= 0:
		return slots

	var fwd: Vector2 = facing.normalized() if facing.length_squared() > 0.0001 else Vector2(0.0, -1.0)
	# Right vector in XZ plane (Y is Z): rotating fwd clockwise by 90 deg gives (-fwd.y, fwd.x)
	var right: Vector2 = Vector2(-fwd.y, fwd.x)

	var mount_scale_x: float = 1.24 if mounted else 1.0
	var mount_scale_z: float = 1.28 if mounted else 1.0
	var sx: float = float(form_def.get("spacing_x", 1.65)) * mount_scale_x
	var sz: float = float(form_def.get("spacing_z", 1.65)) * mount_scale_z
	var shape: String = String(form_def.get("shape", "rect"))

	if shape == "wedge":
		# Triangular cavalry/assault spearhead: row 0 = 1 (or 2 if wide), row r = min(max_w, start + r)
		var max_row_w: int = maxi(3, cols + 2)
		var placed: int = 0
		var row_counts: Array[int] = []
		var r: int = 0
		while placed < slot_count:
			var rc: int = mini(slot_count - placed, mini(max_row_w, 1 + r))
			row_counts.append(rc)
			placed += rc
			r += 1
		var total_rows: int = row_counts.size()
		var depth_offset: float = float(total_rows - 1) * 0.45 * sz
		for row_idx in range(total_rows):
			var rc: int = row_counts[row_idx]
			var z_local: float = depth_offset - float(row_idx) * sz
			for col_idx in range(rc):
				var x_local: float = (float(col_idx) - (float(rc - 1) * 0.5)) * sx
				slots.append(center + right * x_local + fwd * z_local)
	else:
		# Rectangle formation centered at center
		var safe_cols: int = clampi(cols, 1, maxi(1, slot_count))
		var total_rows: int = int(ceil(float(slot_count) / float(safe_cols)))
		var depth_offset: float = float(total_rows - 1) * 0.5 * sz
		for i in range(slot_count):
			var row_idx: int = i / safe_cols
			var col_idx: int = i % safe_cols
			var row_len: int = mini(safe_cols, slot_count - row_idx * safe_cols)
			var x_local: float = (float(col_idx) - (float(row_len - 1) * 0.5)) * sx
			var z_local: float = depth_offset - float(row_idx) * sz
			slots.append(center + right * x_local + fwd * z_local)

	return slots


func refresh_cache() -> void:
	var sum_pos: Vector2 = Vector2.ZERO
	var sum_speed: float = 0.0
	var sum_stamina: float = 0.0
	var count: int = 0
	var unengaged: int = 0
	var any_melee: bool = false
	for s in soldiers:
		if s.alive and not s.exited_map:
			sum_pos += s.pos
			sum_speed += s.vel.length()
			sum_stamina += s.stamina
			count += 1
			if s.in_melee:
				any_melee = true
			else:
				unengaged += 1
	cached_alive_count = count
	cached_unengaged_count = unengaged
	engaged_in_melee = any_melee
	if count > 0:
		cached_centroid = sum_pos / float(count)
		cached_avg_speed = sum_speed / float(count)
		cached_avg_stamina = sum_stamina / float(count)
	else:
		cached_avg_speed = 0.0
		cached_avg_stamina = 0.0


func get_alive_count() -> int:
	return cached_alive_count


func has_unengaged_targets() -> bool:
	return cached_unengaged_count > 0


func get_fighting_count() -> int:
	if order == Order.ROUTING:
		return 0
	return cached_alive_count


func get_routed_count() -> int:
	var n: int = 0
	for s in soldiers:
		if s.alive and s.routing:
			n += 1
	return n


func get_casualty_count() -> int:
	var n: int = 0
	for s in soldiers:
		if not s.alive:
			n += 1
	return n


func get_hero_hp() -> float:
	if soldiers.is_empty():
		return 0.0
	var s: SoldierSim = soldiers[0]
	return maxf(0.0, s.hp) if s.alive else 0.0


func get_hero_max_hp() -> float:
	if soldiers.is_empty():
		return 1.0
	return maxf(1.0, soldiers[0].max_hp)


func get_hero_hp_ratio() -> float:
	return clampf(get_hero_hp() / get_hero_max_hp(), 0.0, 1.0)


func get_total_kills() -> int:
	var k: int = 0
	for s in soldiers:
		k += s.kills
	return k


func get_centroid() -> Vector2:
	return cached_centroid


func get_average_speed() -> float:
	return cached_avg_speed


func get_average_stamina() -> float:
	return cached_avg_stamina


func get_fatigue_tier() -> int:
	return SoldierSim.get_fatigue_tier(cached_avg_stamina)


func get_fatigue_label_zh() -> String:
	return SoldierSim.get_fatigue_label_zh(cached_avg_stamina)


func can_rally() -> bool:
	if order != Order.ROUTING or shattered:
		return false
	if is_hero_squad:
		return cached_alive_count >= 1
	if cached_alive_count < 3:
		return false
	var alive_ratio: float = float(cached_alive_count) / float(maxi(1, initial_count))
	return alive_ratio >= 0.25


func is_mounted() -> bool:
	return bool(unit_def.get("mounted", false))


func is_ranged() -> bool:
	return int(unit_def.get("ammo", 0)) > 0 and float(unit_def.get("attack_range", 2.0)) > 5.0


func is_horse_archer() -> bool:
	return is_mounted() and is_ranged()


static func compute_horse_archer_skirmish_steer(
	origin: Vector2,
	threat_pos: Vector2,
	target_pos_in: Vector2,
	kiting_close: bool,
	dist_target: float,
	max_standoff: float,
	ideal_r: float,
	orbit_sign: float,
	default_away_y: float,
	step_close: float,
	step_far: float,
	step_orbit: float,
	inward_blend_normal: float = 0.48
) -> Dictionary:
	## Shared Cantabrian-circle orbit, close-threat kiting, and border corner-peel steering
	## used by both BattleWorld (per-soldier skirmish) and BattleAI (squad-level skirmish).
	var near_edge: bool = absf(origin.x) > 54.0 or absf(origin.y) > 54.0
	var inward: Vector2 = (-origin).normalized() if near_edge else Vector2.ZERO
	var next_orbit: float = orbit_sign

	var away_threat: Vector2 = (origin - threat_pos).normalized()
	if away_threat.length_squared() < 0.001:
		away_threat = Vector2(0.0, default_away_y)
	var away_tgt: Vector2 = (origin - target_pos_in).normalized()
	if away_tgt.length_squared() < 0.001:
		away_tgt = away_threat

	var tang_threat: Vector2 = Vector2(-away_threat.y, away_threat.x) * next_orbit
	if near_edge and tang_threat.dot(inward) < 0.0:
		next_orbit = -next_orbit
		tang_threat = -tang_threat

	var steer: Vector2
	var step_dist: float
	if kiting_close:
		steer = (away_threat * 0.72 + tang_threat * 0.68).normalized()
		step_dist = step_close
	elif dist_target > max_standoff:
		var tang_t: Vector2 = Vector2(-away_tgt.y, away_tgt.x) * next_orbit
		steer = (-away_tgt * 0.72 + tang_t * 0.56).normalized()
		step_dist = step_far
	else:
		var tang_t: Vector2 = Vector2(-away_tgt.y, away_tgt.x) * next_orbit
		if near_edge and tang_t.dot(inward) < 0.0:
			tang_t = -tang_t
		var radial_bias: float = clampf((ideal_r - dist_target) / 10.0, -0.35, 0.55)
		steer = (tang_t * 0.86 + away_tgt * radial_bias).normalized()
		step_dist = step_orbit

	if near_edge:
		if kiting_close and inward.dot(away_threat) < 0.0:
			# Pursuer is between us and map center: peel tangentially along border instead of riding through them
			steer = (tang_threat * 0.86 + away_threat * 0.34 + inward * 0.22).normalized()
		else:
			steer = (steer * inward_blend_normal + inward * 0.85).normalized()

	return {"steer": steer, "step": step_dist, "orbit_sign": next_orbit}


func has_ammo() -> bool:
	if not is_ranged():
		return false
	for s in soldiers:
		if s.alive and not s.routing and not s.exited_map and s.ammo > 0:
			return true
	return false


func get_max_ammo() -> int:
	return int(unit_def.get("ammo", 0)) if is_ranged() else 0


func get_average_ammo() -> float:
	if not is_ranged():
		return 0.0
	var total_ammo: int = 0
	var count: int = 0
	for s in soldiers:
		if s.is_active():
			total_ammo += s.ammo
			count += 1
	return float(total_ammo) / float(count) if count > 0 else 0.0


func has_thrown_weapon() -> bool:
	return int(unit_def.get("thrown_ammo", 0)) > 0 and float(unit_def.get("thrown_range", 0.0)) > 4.0


func get_thrown_weapon_kind() -> String:
	return String(unit_def.get("thrown_weapon", ""))


func has_thrown_ammo() -> bool:
	if not has_thrown_weapon():
		return false
	for s in soldiers:
		if s.alive and not s.routing and not s.exited_map and s.thrown_ammo > 0:
			return true
	return false


func get_max_thrown_ammo() -> int:
	return int(unit_def.get("thrown_ammo", 0)) if has_thrown_weapon() else 0


func get_average_thrown_ammo() -> float:
	if not has_thrown_weapon():
		return 0.0
	var total_t: int = 0
	var count: int = 0
	for s in soldiers:
		if s.is_active():
			total_t += s.thrown_ammo
			count += 1
	return float(total_t) / float(count) if count > 0 else 0.0


func is_braced() -> bool:
	## Stationary or slow infantry/pikemen holding formation are braced against frontal cavalry charges.
	if order == Order.ROUTING or is_mounted() or cached_alive_count <= 0:
		return false
	var speed_limit: float = 2.1 if order == Order.HOLD else 1.45
	if cached_avg_speed > speed_limit:
		return false
	var anti_cav: float = float(unit_def.get("anti_cavalry_mult", 1.0))
	if order == Order.HOLD or formation_id == "shield_wall":
		return true
	if anti_cav >= 1.5 and (engaged_in_melee or cached_centroid.distance_to(target_pos) < 5.5):
		return true
	return false


func has_living_commander() -> bool:
	if not is_commander_squad:
		return false
	for s in soldiers:
		if s.is_commander and s.alive and not s.routing and not s.exited_map:
			return true
	return false


func get_commander_position() -> Vector2:
	if not is_commander_squad:
		return cached_centroid
	for s in soldiers:
		if s.is_commander and s.alive and not s.exited_map:
			return s.pos
	return cached_centroid


func get_order_label_zh() -> String:
	match order:
		Order.HOLD:
			return "驻守"
		Order.MOVE:
			return "行军"
		Order.ATTACK_SQUAD:
			return "接战"
		Order.CHARGE:
			return "冲锋"
		Order.ROUTING:
			return "溃散" if shattered else "溃逃"
	return "待命"
